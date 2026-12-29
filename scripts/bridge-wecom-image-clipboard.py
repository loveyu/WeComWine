#!/usr/bin/env python3

"""将 Wayland/桌面图片剪贴板以非 INCR 的 X11 image/bmp 方式桥接给企业微信。

根因背景：
1. Deepin Wine 10 官方 winex11.so 的 read_property() 在处理 X11 INCR 分块传输时，
   调用 XDeleteProperty 后未立即 XFlush，导致后续 XCheckTypedWindowEvent 等待超时，
   任何超过 INCR 阈值（xclip 约 1 MiB、XWayland 约 256 KiB）的图片都无法导入 CF_DIB。
2. xclip 0.13 一旦在 INCR 状态被请求方放弃便会永久卡死并泄漏驻留进程，同时覆盖掉原
   image/png 格式；旧脚本每 0.5 秒轮询 copyq + magick 也会造成极高的空闲 CPU 占用。

本守护进程在 Wayland 下通过 wl-paste --watch 事件驱动监听（无 wl-paste 时回退 copyq），
并用单一 X11 线程直接托管 CLIPBOARD 选区，通过 PropModeReplace + PropModeAppend 分块写入
属性（绝不使用 INCR），同时保留原始 image/* 格式供 Wayland 应用继续粘贴。
"""

from __future__ import annotations

import ctypes
import ctypes.util
from datetime import datetime
import hashlib
import os
from pathlib import Path
import queue
import secrets
import select
import shutil
import signal
import stat
import struct
import subprocess
import sys
import threading
import time
from urllib.parse import unquote, urlsplit


MARKER_MIME = "application/x-wecom-clipboard-bridge"
IMAGE_MIME_PRIORITY = (
    "image/png",
    "image/webp",
    "image/jpeg",
    "image/jpg",
    "image/tiff",
    "image/bmp",
    "image/x-bmp",
    "image/x-MS-bmp",
)
BMP_MIMES = frozenset(("image/bmp", "image/x-bmp", "image/x-MS-bmp"))
MAGICK_FORMAT_MAP = {
    "image/png": "png",
    "image/webp": "webp",
    "image/jpeg": "jpeg",
    "image/jpg": "jpeg",
    "image/gif": "gif",
    "image/tiff": "tiff",
    "image/bmp": "bmp",
    "image/x-bmp": "bmp",
    "image/x-MS-bmp": "bmp",
}
IMAGE_EXT_MIME_MAP = {
    ".png": "image/png",
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".bmp": "image/bmp",
    ".webp": "image/webp",
    ".gif": "image/gif",
    ".tif": "image/tiff",
    ".tiff": "image/tiff",
}
WECOM_SANDBOX_PREFIX_MAP = (
    (
        "/var/data/wine-wecom-deepin/",
        ".var/app/io.github.loveyu.WeComWine.Deepin/data/wine-wecom-deepin/drive_c",
    ),
    (
        "/var/data/wine-wecom/",
        ".var/app/io.github.loveyu.WeComWine/data/wine-wecom/drive_c",
    ),
)
PLAIN_TEXT_MIMES = frozenset((
    "text/plain",
    "text/plain;charset=utf-8",
    "UTF8_STRING",
    "STRING",
    "TEXT",
))
WINE_CLIPBOARD_MIMES = frozenset((
    "Wine Marshalled DataObject",
    "Ole Private Data",
    "DataObject",
    "Embed Source",
    "Embedded Object",
))

MAX_SOURCE_BYTES = 64 * 1024 * 1024
MAX_BMP_BYTES = 128 * 1024 * 1024
MAX_CHUNK_BYTES = 512 * 1024
WINE_CLAIM_GRACE_SECONDS = 1.0

# X11 常量
PROP_MODE_REPLACE = 0
PROP_MODE_APPEND = 2
EVENT_PROPERTY_NOTIFY = 28
EVENT_SELECTION_CLEAR = 29
EVENT_SELECTION_REQUEST = 30
EVENT_SELECTION_NOTIFY = 31
PROPERTY_CHANGE_MASK = 1 << 22
XFIXES_SET_SELECTION_OWNER_MASK = 1 << 0
XRES_CLIENT_ID_PID_MASK = 1 << 1


class XSelectionRequestEvent(ctypes.Structure):
    _fields_ = [
        ("type", ctypes.c_int),
        ("serial", ctypes.c_ulong),
        ("send_event", ctypes.c_int),
        ("display", ctypes.c_void_p),
        ("owner", ctypes.c_ulong),
        ("requestor", ctypes.c_ulong),
        ("selection", ctypes.c_ulong),
        ("target", ctypes.c_ulong),
        ("property", ctypes.c_ulong),
        ("time", ctypes.c_ulong),
    ]


class XSelectionEvent(ctypes.Structure):
    _fields_ = [
        ("type", ctypes.c_int),
        ("serial", ctypes.c_ulong),
        ("send_event", ctypes.c_int),
        ("display", ctypes.c_void_p),
        ("requestor", ctypes.c_ulong),
        ("selection", ctypes.c_ulong),
        ("target", ctypes.c_ulong),
        ("property", ctypes.c_ulong),
        ("time", ctypes.c_ulong),
    ]


class XSelectionClearEvent(ctypes.Structure):
    _fields_ = [
        ("type", ctypes.c_int),
        ("serial", ctypes.c_ulong),
        ("send_event", ctypes.c_int),
        ("display", ctypes.c_void_p),
        ("window", ctypes.c_ulong),
        ("selection", ctypes.c_ulong),
        ("time", ctypes.c_ulong),
    ]


class XPropertyEvent(ctypes.Structure):
    _fields_ = [
        ("type", ctypes.c_int),
        ("serial", ctypes.c_ulong),
        ("send_event", ctypes.c_int),
        ("display", ctypes.c_void_p),
        ("window", ctypes.c_ulong),
        ("atom", ctypes.c_ulong),
        ("time", ctypes.c_ulong),
        ("state", ctypes.c_int),
    ]


class XFixesSelectionNotifyEvent(ctypes.Structure):
    _fields_ = [
        ("type", ctypes.c_int),
        ("serial", ctypes.c_ulong),
        ("send_event", ctypes.c_int),
        ("display", ctypes.c_void_p),
        ("window", ctypes.c_ulong),
        ("subtype", ctypes.c_int),
        ("owner", ctypes.c_ulong),
        ("selection", ctypes.c_ulong),
        ("timestamp", ctypes.c_ulong),
        ("selection_timestamp", ctypes.c_ulong),
    ]


class XEvent(ctypes.Union):
    _fields_ = [
        ("type", ctypes.c_int),
        ("xproperty", XPropertyEvent),
        ("xselectionclear", XSelectionClearEvent),
        ("xselectionrequest", XSelectionRequestEvent),
        ("xselection", XSelectionEvent),
        ("xfixes", XFixesSelectionNotifyEvent),
        ("pad", ctypes.c_long * 24),
    ]


class XResClientIdSpec(ctypes.Structure):
    _fields_ = [
        ("client", ctypes.c_ulong),
        ("mask", ctypes.c_uint),
    ]


class XResClientIdValue(ctypes.Structure):
    _fields_ = [
        ("spec", XResClientIdSpec),
        ("length", ctypes.c_long),
        ("value", ctypes.c_void_p),
    ]


def iso_now() -> str:
    return datetime.now().astimezone().isoformat(timespec="seconds")


def write_status(status_file: Path, stage: str, detail: str = "") -> None:
    status_file.parent.mkdir(parents=True, exist_ok=True)
    content = (
        f"updated_at={iso_now()}\n"
        f"stage={stage}\n"
        f"detail={detail}\n"
    )
    tmp_file = status_file.parent / f".{status_file.name}.tmp.{os.getpid()}"
    try:
        tmp_file.write_text(content, encoding="utf-8")
        os.replace(tmp_file, status_file)
    except OSError:
        try:
            tmp_file.unlink(missing_ok=True)
        except OSError:
            pass
        raise


def select_image_mime(mime_types: list[str] | set[str]) -> str | None:
    available = {item.strip() for item in mime_types if item.strip()}
    for candidate in IMAGE_MIME_PRIORITY:
        if candidate in available:
            return candidate
    return None


def find_plain_text_mime(mime_types: list[str] | set[str]) -> str | None:
    available = {item.strip() for item in mime_types if item.strip()}
    for candidate in (
        "text/plain;charset=utf-8",
        "text/plain",
        "UTF8_STRING",
        "STRING",
        "TEXT",
    ):
        if candidate in available:
            return candidate
    return None


def is_wine_mime_set(mime_types: list[str] | set[str]) -> bool:
    available = {item.strip() for item in mime_types if item.strip()}
    return bool(available & WINE_CLIPBOARD_MIMES)


def is_wine_cmdline(cmdline: str) -> bool:
    lower = cmdline.lower()
    if not lower:
        return False
    return (
        "explorer.exe" in lower
        or "wxwork.exe" in lower
        or ".exe" in lower
        or "/wine" in lower
        or "wineserver" in lower
    )


def parse_bmp_dimensions(data: bytes) -> tuple[int, int] | None:
    """校验是否为 Wine import_image_bmp 可直接导入的未压缩 BMP3/DIB，并返回宽高。"""
    if len(data) < 54 or data[:2] != b"BM":
        return None
    _sig, _file_size, _r1, _r2, off_bits = struct.unpack_from("<2sIHHI", data, 0)
    if off_bits < 54 or off_bits >= len(data):
        return None
    (
        bi_size,
        width,
        height,
        planes,
        bit_count,
        compression,
        _size_image,
        _xppm,
        _yppm,
        _clr_used,
        _clr_imp,
    ) = struct.unpack_from("<IiiHHIIiiII", data, 14)
    if bi_size != 40 or planes != 1 or compression != 0:
        return None
    if bit_count not in (24, 32):
        return None
    abs_height = abs(height)
    if width <= 0 or abs_height <= 0:
        return None
    row_stride = ((width * bit_count + 31) // 32) * 4
    if off_bits + row_stride * abs_height > len(data):
        return None
    return width, abs_height


def _read_bounded_stdout(
    cmd: list[str],
    max_bytes: int,
    timeout: float,
    input_bytes: bytes | None = None,
) -> tuple[int, bytes]:
    """流式读取子进程 stdout，超过 max_bytes 立即终止，避免大输出触发 OOM。"""
    try:
        proc = subprocess.Popen(
            cmd,
            stdin=subprocess.PIPE if input_bytes is not None else subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
        )
    except OSError:
        return -1, b""

    def _feed_stdin(pipe: object, payload: bytes) -> None:
        try:
            pipe.write(payload)  # type: ignore[attr-defined]
            pipe.close()  # type: ignore[attr-defined]
        except OSError:
            pass

    feeder: threading.Thread | None = None
    if input_bytes is not None and proc.stdin is not None:
        feeder = threading.Thread(target=_feed_stdin, args=(proc.stdin, input_bytes), daemon=True)
        feeder.start()

    assert proc.stdout is not None
    fd = proc.stdout.fileno()
    os.set_blocking(fd, False)
    chunks: list[bytes] = []
    total = 0
    deadline = time.monotonic() + timeout
    overflowed = False
    timed_out = False

    try:
        while True:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                timed_out = True
                break
            try:
                readable, _, _ = select.select([fd], [], [], min(remaining, 0.2))
            except InterruptedError:
                continue
            if not readable:
                if proc.poll() is not None:
                    # 再尝试读空残留管道缓冲
                    try:
                        while True:
                            part = os.read(fd, 65536)
                            if not part:
                                break
                            total += len(part)
                            if total > max_bytes:
                                overflowed = True
                                break
                            chunks.append(part)
                    except BlockingIOError:
                        pass
                    break
                continue
            eof = False
            try:
                while True:
                    part = os.read(fd, 65536)
                    if not part:
                        eof = True
                        break
                    total += len(part)
                    if total > max_bytes:
                        overflowed = True
                        break
                    chunks.append(part)
            except BlockingIOError:
                pass
            if overflowed or eof:
                break
    finally:
        if overflowed or timed_out or proc.poll() is None:
            proc.kill()
        try:
            proc.wait(timeout=2)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait(timeout=1)
        try:
            proc.stdout.close()
        except OSError:
            pass
        if feeder is not None:
            feeder.join(timeout=1)

    if overflowed or timed_out:
        return -1, b""
    return proc.returncode if proc.returncode is not None else -1, b"".join(chunks)


def resolve_wecom_sandbox_image_uri(
    uri_list_bytes: bytes,
    home_dir: str | None = None,
) -> tuple[Path, str] | None:
    """将企业微信沙箱内的单张图片 file:// URI 映射并校验为宿主机 drive_c 中的真实图片文件。"""
    lines = [
        line.strip()
        for line in uri_list_bytes.decode("utf-8", errors="ignore").splitlines()
        if line.strip() and not line.strip().startswith("#")
    ]
    if len(lines) != 1:
        return None
    parsed = urlsplit(lines[0])
    if parsed.scheme.lower() != "file" or parsed.netloc not in ("", "localhost"):
        return None
    sandbox_path = unquote(parsed.path)
    base_home = Path(home_dir) if home_dir is not None else Path.home()

    for sandbox_root, host_drive_c_rel in WECOM_SANDBOX_PREFIX_MAP:
        if not sandbox_path.startswith(sandbox_root):
            continue
        sub = sandbox_path[len(sandbox_root):]
        if sub.startswith("drive_c/"):
            rel = sub[len("drive_c/"):]
        elif len(sub) >= 14 and sub[:14].lower() == "dosdevices/c:/":
            rel = sub[14:]
        else:
            return None
        if not rel or rel.startswith("/") or ".." in rel.split("/"):
            return None
        resolved_home = base_home.resolve()
        host_root = (resolved_home / host_drive_c_rel).resolve()
        candidate = (host_root / rel).resolve()
        # 禁止 URI 使用 .. 穿越，且符号链接解析后的最终路径必须位于 drive_c 或当前用户 HOME 内
        # （Wine 会将 drive_c/users/<user>/Documents 等目录符号链接到宿主机 ~/Documents）。
        if not (candidate.is_relative_to(host_root) or candidate.is_relative_to(resolved_home)):
            return None
        mime = IMAGE_EXT_MIME_MAP.get(candidate.suffix.lower())
        if mime is None:
            return None
        try:
            st = candidate.stat()
        except OSError:
            return None
        if not stat.S_ISREG(st.st_mode) or st.st_size <= 0 or st.st_size > MAX_SOURCE_BYTES:
            return None
        return candidate, mime
    return None


def convert_to_png(raw_bytes: bytes, source_mime: str, magick: str) -> bytes | None:
    if not raw_bytes or len(raw_bytes) > MAX_SOURCE_BYTES:
        return None
    if source_mime == "image/png" and raw_bytes.startswith(b"\x89PNG\r\n\x1a\n"):
        return raw_bytes
    fmt = MAGICK_FORMAT_MAP.get(source_mime)
    if fmt is None:
        return None
    rc, output = _read_bounded_stdout(
        [
            magick,
            "-limit",
            "area",
            "64MiB",
            "-limit",
            "memory",
            "128MiB",
            "-limit",
            "map",
            "128MiB",
            f"{fmt}:-[0]",
            "png:-",
        ],
        max_bytes=MAX_SOURCE_BYTES,
        timeout=10.0,
        input_bytes=raw_bytes,
    )
    if rc != 0 or not output or len(output) > MAX_SOURCE_BYTES or not output.startswith(b"\x89PNG\r\n\x1a\n"):
        return None
    return output


def convert_to_bmp3(raw_bytes: bytes, source_mime: str, magick: str) -> tuple[bytes, int, int] | None:
    if not raw_bytes or len(raw_bytes) > MAX_SOURCE_BYTES:
        return None
    if source_mime in BMP_MIMES:
        dims = parse_bmp_dimensions(raw_bytes)
        if dims is not None:
            if len(raw_bytes) > MAX_BMP_BYTES:
                return None
            return raw_bytes, dims[0], dims[1]
    fmt = MAGICK_FORMAT_MAP.get(source_mime)
    if fmt is None:
        return None
    rc, output = _read_bounded_stdout(
        [
            magick,
            "-limit",
            "area",
            "64MiB",
            "-limit",
            "memory",
            "128MiB",
            "-limit",
            "map",
            "128MiB",
            f"{fmt}:-[0]",
            "-background",
            "white",
            "-alpha",
            "remove",
            "-alpha",
            "off",
            "bmp3:-",
        ],
        max_bytes=MAX_BMP_BYTES,
        timeout=10.0,
        input_bytes=raw_bytes,
    )
    if rc != 0 or not output or len(output) > MAX_BMP_BYTES:
        return None
    dims = parse_bmp_dimensions(output)
    if dims is None:
        return None
    return output, dims[0], dims[1]


class ClipboardSource:
    """读取桌面剪贴板 MIME 列表和二进制内容，优先 Wayland wl-paste，回退 copyq。"""

    def __init__(self, mode: str) -> None:
        self.mode = mode

    def list_types(self) -> list[str] | None:
        if self.mode == "wayland":
            cmd = ["wl-paste", "--list-types"]
        else:
            cmd = ["copyq", "clipboard", "?"]
        try:
            proc = subprocess.run(
                cmd,
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                text=True,
                timeout=2,
                check=False,
            )
        except (OSError, subprocess.SubprocessError):
            return None
        if proc.returncode != 0:
            return None
        return [line.strip() for line in proc.stdout.splitlines() if line.strip()]

    def read_mime(self, mime: str, timeout: float = 5.0) -> bytes:
        if self.mode == "wayland":
            cmd = ["wl-paste", "--no-newline", "--type", mime]
        else:
            cmd = ["copyq", "clipboard", mime]
        rc, output = _read_bounded_stdout(cmd, max_bytes=MAX_SOURCE_BYTES, timeout=timeout)
        if rc != 0:
            return b""
        return output


class X11SelectionHost:
    """单线程 X11 CLIPBOARD 选区托管器，使用 PropModeAppend 零 INCR 交付图片。"""

    ERROR_HANDLER = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_void_p, ctypes.c_void_p)

    def __init__(self) -> None:
        lib_name = ctypes.util.find_library("X11") or "libX11.so.6"
        self.lib = ctypes.CDLL(lib_name)
        self._configure_xlib()
        self._error_handler = self.ERROR_HANDLER(self._ignore_x_error)
        self.lib.XSetErrorHandler(self._error_handler)

        self.display = self.lib.XOpenDisplay(None)
        if not self.display:
            raise RuntimeError("无法连接 X11 DISPLAY")

        self.fd = self.lib.XConnectionNumber(self.display)
        self.root = self.lib.XDefaultRootWindow(self.display)
        # 轮换两个隐藏窗口作为 CLIPBOARD owner，确保每次图片更新都会触发 Wine 的选区变更通知。
        self.windows = (
            self.lib.XCreateSimpleWindow(self.display, self.root, 0, 0, 1, 1, 0, 0, 0),
            self.lib.XCreateSimpleWindow(self.display, self.root, 0, 0, 1, 1, 0, 0, 0),
        )
        for win in self.windows:
            self.lib.XSelectInput(self.display, win, PROPERTY_CHANGE_MASK)
        self.active_index = 0
        self.active_window: int | None = None
        self.selection_timestamp = 0
        self.current_token = ""
        self.current_targets: dict[int, bytes] = {}

        self._atom_cache: dict[str, int] = {}
        self.a_clipboard = self.atom("CLIPBOARD")
        self.a_targets = self.atom("TARGETS")
        self.a_timestamp = self.atom("TIMESTAMP")
        self.a_atom = self.atom("ATOM")
        self.a_integer = self.atom("INTEGER")
        self.a_ts_prop = self.atom("_WECOM_CLIPBOARD_TS")

        max_req = self.lib.XExtendedMaxRequestSize(self.display) or self.lib.XMaxRequestSize(self.display)
        max_bytes = max(65536, int(max_req) * 4 - 4096)
        self.chunk_size = min(MAX_CHUNK_BYTES, max_bytes)

        self.xfixes_event_base: int | None = None
        self._init_xfixes()
        self.xres = self._init_xres()

        self.last_wine_claim_monotonic = 0.0
        self.wine_claim_consumed = True

        self._cmd_queue: queue.Queue[tuple] = queue.Queue()
        self._wakeup_r, self._wakeup_w = os.pipe()
        os.set_blocking(self._wakeup_r, False)
        os.set_blocking(self._wakeup_w, False)
        self._stop = False

    @staticmethod
    def _ignore_x_error(_display: ctypes.c_void_p, _event: ctypes.c_void_p) -> int:
        # 请求方窗口可能在传输期间销毁，忽略瞬态 BadWindow 等 X 错误，保证守护进程不崩溃。
        return 0

    def _configure_xlib(self) -> None:
        self.lib.XOpenDisplay.argtypes = [ctypes.c_char_p]
        self.lib.XOpenDisplay.restype = ctypes.c_void_p
        self.lib.XCloseDisplay.argtypes = [ctypes.c_void_p]
        self.lib.XCloseDisplay.restype = ctypes.c_int
        self.lib.XConnectionNumber.argtypes = [ctypes.c_void_p]
        self.lib.XConnectionNumber.restype = ctypes.c_int
        self.lib.XDefaultRootWindow.argtypes = [ctypes.c_void_p]
        self.lib.XDefaultRootWindow.restype = ctypes.c_ulong
        self.lib.XCreateSimpleWindow.argtypes = [
            ctypes.c_void_p, ctypes.c_ulong,
            ctypes.c_int, ctypes.c_int, ctypes.c_uint, ctypes.c_uint,
            ctypes.c_uint, ctypes.c_ulong, ctypes.c_ulong,
        ]
        self.lib.XCreateSimpleWindow.restype = ctypes.c_ulong
        self.lib.XDestroyWindow.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
        self.lib.XDestroyWindow.restype = ctypes.c_int
        self.lib.XSelectInput.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_long]
        self.lib.XSelectInput.restype = ctypes.c_int
        self.lib.XInternAtom.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int]
        self.lib.XInternAtom.restype = ctypes.c_ulong
        self.lib.XSetSelectionOwner.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_ulong, ctypes.c_ulong]
        self.lib.XSetSelectionOwner.restype = ctypes.c_int
        self.lib.XGetSelectionOwner.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
        self.lib.XGetSelectionOwner.restype = ctypes.c_ulong
        self.lib.XChangeProperty.argtypes = [
            ctypes.c_void_p, ctypes.c_ulong, ctypes.c_ulong, ctypes.c_ulong,
            ctypes.c_int, ctypes.c_int, ctypes.c_void_p, ctypes.c_int,
        ]
        self.lib.XChangeProperty.restype = ctypes.c_int
        self.lib.XSendEvent.argtypes = [
            ctypes.c_void_p, ctypes.c_ulong, ctypes.c_int, ctypes.c_long, ctypes.c_void_p,
        ]
        self.lib.XSendEvent.restype = ctypes.c_int
        self.lib.XFlush.argtypes = [ctypes.c_void_p]
        self.lib.XFlush.restype = ctypes.c_int
        self.lib.XPending.argtypes = [ctypes.c_void_p]
        self.lib.XPending.restype = ctypes.c_int
        self.lib.XNextEvent.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
        self.lib.XNextEvent.restype = ctypes.c_int
        self.lib.XMaxRequestSize.argtypes = [ctypes.c_void_p]
        self.lib.XMaxRequestSize.restype = ctypes.c_long
        self.lib.XExtendedMaxRequestSize.argtypes = [ctypes.c_void_p]
        self.lib.XExtendedMaxRequestSize.restype = ctypes.c_long
        self.lib.XSetErrorHandler.argtypes = [self.ERROR_HANDLER]
        self.lib.XSetErrorHandler.restype = ctypes.c_void_p

    def _init_xfixes(self) -> None:
        try:
            lib_name = ctypes.util.find_library("Xfixes") or "libXfixes.so.3"
            xfixes = ctypes.CDLL(lib_name)
            xfixes.XFixesQueryExtension.argtypes = [
                ctypes.c_void_p, ctypes.POINTER(ctypes.c_int), ctypes.POINTER(ctypes.c_int),
            ]
            xfixes.XFixesQueryExtension.restype = ctypes.c_int
            xfixes.XFixesSelectSelectionInput.argtypes = [
                ctypes.c_void_p, ctypes.c_ulong, ctypes.c_ulong, ctypes.c_ulong,
            ]
            ev_base = ctypes.c_int(0)
            err_base = ctypes.c_int(0)
            if xfixes.XFixesQueryExtension(self.display, ctypes.byref(ev_base), ctypes.byref(err_base)):
                self.xfixes_event_base = ev_base.value
                xfixes.XFixesSelectSelectionInput(
                    self.display,
                    self.windows[0],
                    self.a_clipboard,
                    XFIXES_SET_SELECTION_OWNER_MASK,
                )
                self.lib.XFlush(self.display)
        except OSError:
            self.xfixes_event_base = None

    def _init_xres(self) -> ctypes.CDLL | None:
        try:
            lib_name = ctypes.util.find_library("XRes") or "libXRes.so.1"
            xres = ctypes.CDLL(lib_name)
            xres.XResQueryClientIds.argtypes = [
                ctypes.c_void_p,
                ctypes.c_long,
                ctypes.POINTER(XResClientIdSpec),
                ctypes.POINTER(ctypes.c_long),
                ctypes.POINTER(ctypes.POINTER(XResClientIdValue)),
            ]
            xres.XResQueryClientIds.restype = ctypes.c_int
            xres.XResGetClientPid.argtypes = [ctypes.POINTER(XResClientIdValue)]
            xres.XResGetClientPid.restype = ctypes.c_long
            xres.XResClientIdsDestroy.argtypes = [ctypes.c_long, ctypes.POINTER(XResClientIdValue)]
            xres.XResClientIdsDestroy.restype = None
            return xres
        except OSError:
            return None

    def atom(self, name: str) -> int:
        cached = self._atom_cache.get(name)
        if cached is not None:
            return cached
        value = int(self.lib.XInternAtom(self.display, name.encode("ascii"), 0))
        self._atom_cache[name] = value
        return value

    def _owner_pid(self, window: int) -> int:
        if not window or self.xres is None:
            return -1
        spec = XResClientIdSpec(window, XRES_CLIENT_ID_PID_MASK)
        num = ctypes.c_long(0)
        vals = ctypes.POINTER(XResClientIdValue)()
        rc = self.xres.XResQueryClientIds(
            self.display, 1, ctypes.byref(spec), ctypes.byref(num), ctypes.byref(vals)
        )
        if rc != 0 or num.value <= 0:
            return -1
        try:
            return int(self.xres.XResGetClientPid(ctypes.byref(vals[0])))
        finally:
            self.xres.XResClientIdsDestroy(num.value, vals)

    def _is_wine_window(self, window: int) -> bool:
        pid = self._owner_pid(window)
        if pid <= 0:
            return False
        try:
            raw = Path(f"/proc/{pid}/cmdline").read_bytes()
        except OSError:
            return False
        cmdline = raw.replace(b"\x00", b" ").decode("utf-8", errors="ignore")
        return is_wine_cmdline(cmdline)

    def _get_server_timestamp(self, window: int) -> int:
        buf = (ctypes.c_ubyte * 1)(0)
        self.lib.XChangeProperty(
            self.display, window, self.a_ts_prop, self.a_integer, 8, PROP_MODE_APPEND, buf, 0
        )
        self.lib.XFlush(self.display)
        deadline = time.monotonic() + 0.2
        ev = XEvent()
        deferred: list[XEvent] = []
        timestamp = 0
        while time.monotonic() < deadline:
            while self.lib.XPending(self.display) > 0:
                self.lib.XNextEvent(self.display, ctypes.byref(ev))
                if (
                    ev.type == EVENT_PROPERTY_NOTIFY
                    and ev.xproperty.window == window
                    and ev.xproperty.atom == self.a_ts_prop
                ):
                    timestamp = int(ev.xproperty.time)
                    break
                copy_ev = XEvent()
                ctypes.memmove(ctypes.byref(copy_ev), ctypes.byref(ev), ctypes.sizeof(XEvent))
                deferred.append(copy_ev)
            if timestamp:
                break
            select.select([self.fd], [], [], 0.02)
        for pending in deferred:
            self._handle_x_event(pending)
        return timestamp

    def _write_property_no_incr(self, requestor: int, prop: int, target: int, payload: bytes) -> None:
        if not payload:
            empty = (ctypes.c_ubyte * 1)(0)
            self.lib.XChangeProperty(
                self.display, requestor, prop, target, 8, PROP_MODE_REPLACE, empty, 0
            )
            return
        mode = PROP_MODE_REPLACE
        offset = 0
        total = len(payload)
        mv = memoryview(payload)
        while offset < total:
            chunk = bytes(mv[offset : offset + self.chunk_size])
            self.lib.XChangeProperty(
                self.display,
                requestor,
                prop,
                target,
                8,
                mode,
                ctypes.c_char_p(chunk),
                len(chunk),
            )
            mode = PROP_MODE_APPEND
            offset += len(chunk)

    def _handle_selection_request(self, req: XSelectionRequestEvent) -> None:
        prop = req.property if req.property else req.target
        reply_prop = 0

        if (
            self.active_window is not None
            and req.owner == self.active_window
            and req.selection == self.a_clipboard
            and self.current_targets
        ):
            if req.target == self.a_targets:
                atoms = [self.a_targets, self.a_timestamp, *self.current_targets.keys()]
                arr = (ctypes.c_ulong * len(atoms))(*atoms)
                self.lib.XChangeProperty(
                    self.display, req.requestor, prop, self.a_atom, 32, PROP_MODE_REPLACE, arr, len(atoms)
                )
                reply_prop = prop
            elif req.target == self.a_timestamp:
                ts_arr = (ctypes.c_ulong * 1)(self.selection_timestamp)
                self.lib.XChangeProperty(
                    self.display, req.requestor, prop, self.a_integer, 32, PROP_MODE_REPLACE, ts_arr, 1
                )
                reply_prop = prop
            elif req.target in self.current_targets:
                self._write_property_no_incr(req.requestor, prop, req.target, self.current_targets[req.target])
                reply_prop = prop

        notify = XEvent()
        notify.xselection.type = EVENT_SELECTION_NOTIFY
        notify.xselection.display = self.display
        notify.xselection.requestor = req.requestor
        notify.xselection.selection = req.selection
        notify.xselection.target = req.target
        notify.xselection.property = reply_prop
        notify.xselection.time = req.time
        self.lib.XSendEvent(self.display, req.requestor, 0, 0, ctypes.byref(notify))
        self.lib.XFlush(self.display)

    def _handle_x_event(self, ev: XEvent) -> None:
        if ev.type == EVENT_SELECTION_REQUEST:
            self._handle_selection_request(ev.xselectionrequest)
        elif ev.type == EVENT_SELECTION_CLEAR:
            if ev.xselectionclear.selection == self.a_clipboard and ev.xselectionclear.window == self.active_window:
                self.active_window = None
                self.current_token = ""
                self.current_targets = {}
        elif self.xfixes_event_base is not None and ev.type == self.xfixes_event_base:
            owner = int(ev.xfixes.owner)
            if owner and owner not in self.windows and self._is_wine_window(owner):
                self.last_wine_claim_monotonic = time.monotonic()
                self.wine_claim_consumed = False

    def _drain_x_events(self) -> None:
        ev = XEvent()
        while self.lib.XPending(self.display) > 0:
            self.lib.XNextEvent(self.display, ctypes.byref(ev))
            self._handle_x_event(ev)

    def _process_command(self, cmd: tuple) -> None:
        action = cmd[0]
        if action == "publish":
            token, mime_map, done_ev, result_box = cmd[1], cmd[2], cmd[3], cmd[4]
            next_index = 1 - self.active_index
            next_win = self.windows[next_index]
            ts = self._get_server_timestamp(next_win)
            atom_map = {self.atom(mime): payload for mime, payload in mime_map.items()}
            self.active_index = next_index
            self.active_window = next_win
            self.selection_timestamp = ts
            self.current_token = token
            self.current_targets = atom_map
            self.lib.XSetSelectionOwner(self.display, self.a_clipboard, next_win, ts)
            self.lib.XFlush(self.display)
            ok = int(self.lib.XGetSelectionOwner(self.display, self.a_clipboard)) == next_win
            if not ok:
                self.active_window = None
                self.current_token = ""
                self.current_targets = {}
            result_box.append(ok)
            done_ev.set()
        elif action == "release":
            done_ev = cmd[1]
            owner = int(self.lib.XGetSelectionOwner(self.display, self.a_clipboard))
            if owner in self.windows:
                ts = self._get_server_timestamp(owner)
                self.lib.XSetSelectionOwner(self.display, self.a_clipboard, 0, ts)
                self.lib.XFlush(self.display)
            self.active_window = None
            self.current_token = ""
            self.current_targets = {}
            done_ev.set()
        elif action == "query_state":
            done_ev, result_box = cmd[1], cmd[2]
            self._drain_x_events()
            owner = int(self.lib.XGetSelectionOwner(self.display, self.a_clipboard))
            owns = owner in self.windows and self.active_window == owner
            recent_wine = (
                not owns
                and owner != 0
                and not self.wine_claim_consumed
                and (time.monotonic() - self.last_wine_claim_monotonic) < WINE_CLAIM_GRACE_SECONDS
                and self._is_wine_window(owner)
            )
            if recent_wine:
                self.wine_claim_consumed = True
            result_box.append((owns, self.current_token, recent_wine))
            done_ev.set()
        elif action == "stop":
            self._stop = True

    def _notify_wakeup(self) -> None:
        try:
            os.write(self._wakeup_w, b"1")
        except BlockingIOError:
            pass
        except OSError:
            pass

    def publish(self, token: str, mime_map: dict[str, bytes]) -> bool:
        done = threading.Event()
        result: list[bool] = []
        self._cmd_queue.put(("publish", token, mime_map, done, result))
        self._notify_wakeup()
        done.wait(timeout=5.0)
        return bool(result and result[0])

    def release(self) -> None:
        done = threading.Event()
        self._cmd_queue.put(("release", done))
        self._notify_wakeup()
        done.wait(timeout=2.0)

    def query_state(self) -> tuple[bool, str, bool]:
        done = threading.Event()
        result: list[tuple[bool, str, bool]] = []
        self._cmd_queue.put(("query_state", done, result))
        self._notify_wakeup()
        done.wait(timeout=2.0)
        if result:
            return result[0]
        return False, "", False

    def request_stop(self) -> None:
        # 仅设停止标志并通过非阻塞管道唤醒 select，不操作 Queue 锁，信号处理器内调用亦安全无死锁。
        self._stop = True
        self._notify_wakeup()

    def serve_forever(self) -> None:
        try:
            while not self._stop:
                self._drain_x_events()
                while True:
                    try:
                        cmd = self._cmd_queue.get_nowait()
                    except queue.Empty:
                        break
                    self._process_command(cmd)
                    if self._stop:
                        break
                if self._stop:
                    break
                if self.lib.XPending(self.display) > 0:
                    continue
                try:
                    readable, _, _ = select.select([self.fd, self._wakeup_r], [], [], 0.5)
                except InterruptedError:
                    continue
                if self._wakeup_r in readable:
                    try:
                        while os.read(self._wakeup_r, 4096):
                            pass
                    except BlockingIOError:
                        pass
        finally:
            for win in self.windows:
                self.lib.XDestroyWindow(self.display, win)
            self.lib.XCloseDisplay(self.display)
            os.close(self._wakeup_r)
            os.close(self._wakeup_w)


class ImageClipboardBridge:
    def __init__(
        self,
        host: X11SelectionHost,
        source: ClipboardSource,
        magick: str,
        status_file: Path,
        poll_interval: float,
    ) -> None:
        self.host = host
        self.source = source
        self.magick = magick
        self.status_file = status_file
        self.poll_interval = poll_interval
        self.stop_event = threading.Event()
        self._watch_proc: subprocess.Popen[str] | None = None
        self._last_bmp_sha256 = ""
        self._status_is_bridged = False

    def stop(self) -> None:
        self.stop_event.set()
        self.host.request_stop()
        proc = self._watch_proc
        if proc is not None and proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                proc.kill()
                try:
                    proc.wait(timeout=1)
                except subprocess.TimeoutExpired:
                    pass

    def _mark_watching(self) -> None:
        if self._status_is_bridged:
            self._status_is_bridged = False
            write_status(self.status_file, "watching", f"source={self.source.mode},mode=x11-no-incr")

    def _try_bridge_wecom_copied_image(self, types: list[str], owns: bool) -> bool:
        """企业微信复制图片时 Wine 暴露的 image/bmp 读取返回空且 URI 指向沙箱内路径，改为读取宿主机原图重新发布。"""
        if "text/uri-list" not in types or not (set(types) & BMP_MIMES):
            return False
        # text/uri-list 载荷极小，正常读取仅数毫秒；企业微信连续两次声明选区时，较短超时可避免被旧选区拖住 2 秒。
        uri_bytes = self.source.read_mime("text/uri-list", timeout=0.4)
        if not uri_bytes:
            return False
        resolved = resolve_wecom_sandbox_image_uri(uri_bytes)
        if resolved is None:
            return False
        host_path, source_mime = resolved
        try:
            raw_bytes = host_path.read_bytes()
        except OSError:
            return False
        if not raw_bytes or len(raw_bytes) > MAX_SOURCE_BYTES:
            return False

        converted = convert_to_bmp3(raw_bytes, source_mime, self.magick)
        if converted is None:
            write_status(self.status_file, "failed", f"wecom-convert-bmp={source_mime}")
            return True
        bmp_bytes, width, height = converted
        png_bytes = convert_to_png(raw_bytes, source_mime, self.magick)
        if png_bytes is None:
            write_status(self.status_file, "failed", f"wecom-convert-png={source_mime}")
            return True

        bmp_sha256 = hashlib.sha256(bmp_bytes).hexdigest()
        if owns and bmp_sha256 == self._last_bmp_sha256:
            return True

        token = secrets.token_hex(16)
        # 优先提供无损 image/png 供宿主机/Wayland 应用和 CopyQ 使用，同时附带非 INCR 的 image/bmp 供企业微信回粘。
        mime_map: dict[str, bytes] = {
            "image/png": png_bytes,
            "image/bmp": bmp_bytes,
            MARKER_MIME: token.encode("ascii"),
        }
        if self.host.publish(token, mime_map):
            self._last_bmp_sha256 = bmp_sha256
            self._status_is_bridged = True
            dimensions = f"{width}x{height}"
            write_status(
                self.status_file,
                "bridged",
                f"source=wecom-file:{source_mime},format=image/png+image/bmp,size={dimensions},bytes={len(png_bytes)}",
            )
            print(
                f"{iso_now()} image clipboard bridged from WeCom file source={source_mime} "
                f"size={dimensions} png_bytes={len(png_bytes)} bmp_bytes={len(bmp_bytes)}",
                flush=True,
            )
        else:
            write_status(self.status_file, "failed", "x11-selection-owner")
        return True

    def sync_once(self) -> None:
        owns, current_token, recent_wine = self.host.query_state()
        if self.source.mode == "copyq" and owns and not os.environ.get("WAYLAND_DISPLAY"):
            # 纯 X11 会话下任何外部剪贴板变更都会先发 SelectionClear，仍持有选区时无需轮询 copyq。
            return

        types = self.source.list_types()
        if types is None:
            return
        if not types:
            if owns:
                self.host.release()
                self._last_bmp_sha256 = ""
            self._mark_watching()
            return

        if MARKER_MIME in types and owns and current_token:
            marker_val = self.source.read_mime(MARKER_MIME, timeout=2.0).decode("ascii", errors="ignore").strip()
            if marker_val == current_token:
                return

        if self._try_bridge_wecom_copied_image(types, owns):
            return

        if recent_wine:
            # Wine/企业微信刚在 X11 侧写入非图片剪贴板（如文本、普通文件或内部对象），保留原样。
            if not owns:
                self._mark_watching()
            return

        if is_wine_mime_set(types):
            if not owns:
                self._mark_watching()
            return

        image_mime = select_image_mime(types)
        if image_mime is None:
            if owns:
                self.host.release()
                self._last_bmp_sha256 = ""
            self._mark_watching()
            return

        text_mime = find_plain_text_mime(types)
        if text_mime is not None:
            text_bytes = self.source.read_mime(text_mime, timeout=2.0)
            if text_bytes.strip():
                if owns:
                    self.host.release()
                    self._last_bmp_sha256 = ""
                self._mark_watching()
                return

        raw_bytes = self.source.read_mime(image_mime, timeout=5.0)
        if not raw_bytes:
            return

        converted = convert_to_bmp3(raw_bytes, image_mime, self.magick)
        if converted is None:
            write_status(self.status_file, "failed", f"convert={image_mime}")
            return
        bmp_bytes, width, height = converted
        bmp_sha256 = hashlib.sha256(bmp_bytes).hexdigest()

        if owns and bmp_sha256 == self._last_bmp_sha256:
            return

        token = secrets.token_hex(16)
        # 将原图格式（如带透明通道的 image/png）排在 image/bmp 之前，避免 CopyQ 等
        # Wayland 消费方优先读取白底 24-bit BMP 重编码产生重复历史；Wine 仍按自身格式表取 image/bmp。
        mime_map: dict[str, bytes] = {}
        if image_mime not in BMP_MIMES:
            mime_map[image_mime] = raw_bytes
        mime_map["image/bmp"] = bmp_bytes
        mime_map[MARKER_MIME] = token.encode("ascii")

        if self.host.publish(token, mime_map):
            self._last_bmp_sha256 = bmp_sha256
            self._status_is_bridged = True
            dimensions = f"{width}x{height}"
            write_status(
                self.status_file,
                "bridged",
                f"source={self.source.mode}:{image_mime},format=image/bmp,size={dimensions},bytes={len(bmp_bytes)}",
            )
            print(
                f"{iso_now()} image clipboard bridged as BMP source={self.source.mode}:{image_mime} "
                f"size={dimensions} bytes={len(bmp_bytes)}",
                flush=True,
            )
        else:
            write_status(self.status_file, "failed", "x11-selection-owner")

    def _run_wayland_watch(self) -> None:
        self.sync_once()
        while not self.stop_event.is_set():
            try:
                proc = subprocess.Popen(
                    ["wl-paste", "--watch", "printf", "change\\n"],
                    stdout=subprocess.PIPE,
                    stderr=subprocess.DEVNULL,
                    text=True,
                )
            except OSError:
                self.stop_event.wait(1.0)
                continue
            self._watch_proc = proc
            assert proc.stdout is not None
            fd = proc.stdout.fileno()
            os.set_blocking(fd, False)
            while not self.stop_event.is_set():
                if proc.poll() is not None:
                    break
                try:
                    readable, _, _ = select.select([fd], [], [], 0.5)
                except InterruptedError:
                    continue
                if not readable:
                    continue
                chunk = ""
                eof = False
                try:
                    while True:
                        part = os.read(fd, 4096)
                        if not part:
                            eof = True
                            break
                        chunk += part.decode("utf-8", errors="ignore")
                except BlockingIOError:
                    pass
                if chunk:
                    self.sync_once()
                if eof:
                    break
            try:
                proc.stdout.close()
            except OSError:
                pass
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    try:
                        proc.wait(timeout=1)
                    except subprocess.TimeoutExpired:
                        pass
            self._watch_proc = None
            if not self.stop_event.is_set():
                self.stop_event.wait(0.5)

    def _run_poll(self) -> None:
        while not self.stop_event.is_set():
            self.sync_once()
            self.stop_event.wait(self.poll_interval)

    def run_worker(self) -> None:
        if self.source.mode == "wayland":
            self._run_wayland_watch()
        else:
            self._run_poll()


def main() -> int:
    xdg_state_home = os.environ.get("XDG_STATE_HOME") or str(Path.home() / ".local/state")
    state_dir = Path(os.environ.get("WECOM_STATE_DIR") or str(Path(xdg_state_home) / "wecom-flatpak-poc"))
    status_file = state_dir / "image-clipboard-bridge.status"
    try:
        poll_interval = max(0.2, float(os.environ.get("WECOM_IMAGE_CLIPBOARD_POLL_INTERVAL", "0.5")))
    except ValueError:
        poll_interval = 0.5

    magick = shutil.which("magick")
    if magick is None:
        write_status(status_file, "unavailable", "missing=magick")
        print(f"{iso_now()} image clipboard bridge unavailable: missing=magick", flush=True)
        return 0

    if os.environ.get("WAYLAND_DISPLAY") and shutil.which("wl-paste"):
        mode = "wayland"
    elif shutil.which("copyq"):
        mode = "copyq"
    else:
        missing = "wl-paste|copyq"
        write_status(status_file, "unavailable", f"missing={missing}")
        print(f"{iso_now()} image clipboard bridge unavailable: missing={missing}", flush=True)
        return 0

    try:
        host = X11SelectionHost()
    except RuntimeError as error:
        write_status(status_file, "unavailable", f"x11={error}")
        print(f"{iso_now()} image clipboard bridge unavailable: {error}", flush=True)
        return 0

    source = ClipboardSource(mode)
    bridge = ImageClipboardBridge(host, source, magick, status_file, poll_interval)
    write_status(status_file, "watching", f"source={mode},mode=x11-no-incr")

    def _handle_signal(_signum: int, _frame: object) -> None:
        # 信号处理器仅设置无锁标志并唤醒主循环，不在信号上下文中等待子进程或获取 Queue 锁。
        bridge.stop_event.set()
        host.request_stop()

    signal.signal(signal.SIGTERM, _handle_signal)
    signal.signal(signal.SIGINT, _handle_signal)

    worker = threading.Thread(target=bridge.run_worker, name="clipboard-worker", daemon=True)
    worker.start()
    try:
        host.serve_forever()
    finally:
        bridge.stop()
        worker.join(timeout=3.0)
    return 0


if __name__ == "__main__":
    sys.exit(main())
