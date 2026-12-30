#!/usr/bin/env python3

"""Wayland 会话下将企业微信 xembedsniproxy 托盘容器在点击后移出屏幕。

KDE Plasma Wayland 中 xembedsniproxy 会把透明的 X11 override-redirect 容器
移动到托盘图标正上方以转发点击，点击结束后仅清空 X11 ShapeInput 而不移走窗口。
由于该容器位于 KWin UnmanagedLayer（高于面板 DockLayer），KWin 命中测试仍会
拦截后续落在该区域的鼠标事件，导致托盘图标只能点一次、之后彻底无法打开企业微信。
本脚本通过 X11 SubstructureNotify 事件驱动，仅识别企业微信的托盘容器窗口，在
点击完成后将其移至屏幕外安全坐标，不影响 XComposite 图标绘制与未读闪烁更新。
"""

from __future__ import annotations

import argparse
import ctypes
import ctypes.util
from dataclasses import dataclass
from datetime import datetime
import select
import signal
import sys
import time
from typing import Protocol


PARK_X = -256
PARK_Y = -256
PARK_CLEARANCE = 64
MAX_CONTAINER_SIZE = 128
PARK_DELAY_SECONDS = 0.15
SHAPE_RETRY_SECONDS = 0.10
MAX_SHAPE_RETRIES = 10
FALLBACK_RESCAN_INTERVAL_SECONDS = 15.0

SUBSTRUCTURE_NOTIFY_MASK = 1 << 19
EVENT_DESTROY_NOTIFY = 17
EVENT_MAP_NOTIFY = 19
EVENT_REPARENT_NOTIFY = 21
EVENT_CONFIGURE_NOTIFY = 22
IS_VIEWABLE = 2
SHAPE_INPUT = 2

WECOM_TRAY_RES_CLASSES = frozenset({b"com.qq.weixin.work.deepin", b"wxwork.exe"})
WECOM_PREFIX_MARKERS = (
    b"/wine-wecom-deepin",
    b"/wine-wecom",
    b"/wecom-flatpak-poc/wine-prefix",
)


class XWindowAttributes(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_int),
        ("y", ctypes.c_int),
        ("width", ctypes.c_int),
        ("height", ctypes.c_int),
        ("border_width", ctypes.c_int),
        ("depth", ctypes.c_int),
        ("visual", ctypes.c_void_p),
        ("root", ctypes.c_ulong),
        ("c_class", ctypes.c_int),
        ("bit_gravity", ctypes.c_int),
        ("win_gravity", ctypes.c_int),
        ("backing_store", ctypes.c_int),
        ("backing_planes", ctypes.c_ulong),
        ("backing_pixel", ctypes.c_ulong),
        ("save_under", ctypes.c_int),
        ("colormap", ctypes.c_ulong),
        ("map_installed", ctypes.c_int),
        ("map_state", ctypes.c_int),
        ("all_event_masks", ctypes.c_long),
        ("your_event_mask", ctypes.c_long),
        ("do_not_propagate_mask", ctypes.c_long),
        ("override_redirect", ctypes.c_int),
        ("screen", ctypes.c_void_p),
    ]


class XDestroyWindowEvent(ctypes.Structure):
    _fields_ = [
        ("type", ctypes.c_int),
        ("serial", ctypes.c_ulong),
        ("send_event", ctypes.c_int),
        ("display", ctypes.c_void_p),
        ("event", ctypes.c_ulong),
        ("window", ctypes.c_ulong),
    ]


class XMapEvent(ctypes.Structure):
    _fields_ = [
        ("type", ctypes.c_int),
        ("serial", ctypes.c_ulong),
        ("send_event", ctypes.c_int),
        ("display", ctypes.c_void_p),
        ("event", ctypes.c_ulong),
        ("window", ctypes.c_ulong),
        ("override_redirect", ctypes.c_int),
    ]


class XReparentEvent(ctypes.Structure):
    _fields_ = [
        ("type", ctypes.c_int),
        ("serial", ctypes.c_ulong),
        ("send_event", ctypes.c_int),
        ("display", ctypes.c_void_p),
        ("event", ctypes.c_ulong),
        ("window", ctypes.c_ulong),
        ("parent", ctypes.c_ulong),
        ("x", ctypes.c_int),
        ("y", ctypes.c_int),
        ("override_redirect", ctypes.c_int),
    ]


class XConfigureEvent(ctypes.Structure):
    _fields_ = [
        ("type", ctypes.c_int),
        ("serial", ctypes.c_ulong),
        ("send_event", ctypes.c_int),
        ("display", ctypes.c_void_p),
        ("event", ctypes.c_ulong),
        ("window", ctypes.c_ulong),
        ("x", ctypes.c_int),
        ("y", ctypes.c_int),
        ("width", ctypes.c_int),
        ("height", ctypes.c_int),
        ("border_width", ctypes.c_int),
        ("above", ctypes.c_ulong),
        ("override_redirect", ctypes.c_int),
    ]


class XEvent(ctypes.Union):
    _fields_ = [
        ("type", ctypes.c_int),
        ("xdestroywindow", XDestroyWindowEvent),
        ("xmap", XMapEvent),
        ("xreparent", XReparentEvent),
        ("xconfigure", XConfigureEvent),
        ("pad", ctypes.c_long * 24),
    ]


class XRectangle(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_short),
        ("y", ctypes.c_short),
        ("width", ctypes.c_ushort),
        ("height", ctypes.c_ushort),
    ]


@dataclass(frozen=True)
class WindowGeom:
    x: int
    y: int
    width: int
    height: int
    map_state: int
    override_redirect: bool


@dataclass(frozen=True)
class SubstructureEvent:
    kind: str
    window: int
    parent: int = 0
    x: int = 0
    y: int = 0
    width: int = 0
    height: int = 0
    override_redirect: bool = False


class X11Backend(Protocol):
    root: int

    def query_children(self, window: int) -> list[int]: ...
    def get_window_geom(self, window: int) -> WindowGeom | None: ...
    def get_wm_class(self, window: int) -> tuple[bytes, bytes] | None: ...
    def get_window_opacity(self, window: int) -> int | None: ...
    def has_xembed_info(self, window: int) -> bool: ...
    def get_wine_prefix(self, window: int) -> bytes | None: ...
    def has_empty_input_shape(self, window: int) -> bool | None: ...
    def move_window(self, window: int, x: int, y: int) -> None: ...
    def wait_events(self, timeout: float) -> list[SubstructureEvent]: ...
    def close(self) -> None: ...


def parse_wm_class(raw: bytes) -> tuple[bytes, bytes] | None:
    parts = [part.lower() for part in raw.split(b"\0") if part]
    if len(parts) < 2:
        return None
    return parts[0], parts[1]


def is_wecom_tray_icon_identity(
    wm_class: tuple[bytes, bytes] | None, wine_prefix: bytes | None
) -> bool:
    if wm_class is None:
        return False
    res_name, res_class = wm_class
    if res_name != b"explorer.exe":
        return False
    if res_class in WECOM_TRAY_RES_CLASSES:
        return True
    if wine_prefix:
        normalized = wine_prefix.strip(b"\0").lower()
        return any(
            normalized.endswith(marker) or marker + b"/" in normalized
            for marker in WECOM_PREFIX_MARKERS
        )
    return False


def is_container_size(width: int, height: int) -> bool:
    return 1 <= width <= MAX_CONTAINER_SIZE and 1 <= height <= MAX_CONTAINER_SIZE


def is_parked(x: int, y: int, width: int, height: int) -> bool:
    # 留足负坐标余量，避免 KWin 在高缩放下给窗口边界增加的命中区触及屏幕左上角。
    return x + width <= -PARK_CLEARANCE and y + height <= -PARK_CLEARANCE


class X11:
    ERROR_HANDLER = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_void_p, ctypes.c_void_p)

    def __init__(self) -> None:
        x11_name = ctypes.util.find_library("X11") or "libX11.so.6"
        self.lib = ctypes.CDLL(x11_name)
        self._configure_x11()
        self.xext = self._load_xext()
        self._error_handler = self.ERROR_HANDLER(self._ignore_x_error)
        self.lib.XSetErrorHandler(self._error_handler)

        self.display = self.lib.XOpenDisplay(None)
        if not self.display:
            raise RuntimeError("无法连接 X11 DISPLAY")
        self.root = self.lib.XDefaultRootWindow(self.display)
        self.cardinal = self.atom("CARDINAL")
        self.wm_class = self.atom("WM_CLASS")
        self.window_opacity = self.atom("_NET_WM_WINDOW_OPACITY")
        self.xembed_info = self.atom("_XEMBED_INFO")
        self.wine_prefix = self.atom("__wine_prefix")
        self.fd = self.lib.XConnectionNumber(self.display)
        self.lib.XSelectInput(self.display, self.root, SUBSTRUCTURE_NOTIFY_MASK)
        self.lib.XFlush(self.display)

    @staticmethod
    def _ignore_x_error(_display: ctypes.c_void_p, _event: ctypes.c_void_p) -> int:
        # X11 窗口可能在枚举与属性查询之间销毁，忽略瞬时 BadWindow 等错误。
        return 0

    def _configure_x11(self) -> None:
        self.lib.XOpenDisplay.argtypes = [ctypes.c_char_p]
        self.lib.XOpenDisplay.restype = ctypes.c_void_p
        self.lib.XDefaultRootWindow.argtypes = [ctypes.c_void_p]
        self.lib.XDefaultRootWindow.restype = ctypes.c_ulong
        self.lib.XInternAtom.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int]
        self.lib.XInternAtom.restype = ctypes.c_ulong
        self.lib.XQueryTree.argtypes = [
            ctypes.c_void_p,
            ctypes.c_ulong,
            ctypes.POINTER(ctypes.c_ulong),
            ctypes.POINTER(ctypes.c_ulong),
            ctypes.POINTER(ctypes.POINTER(ctypes.c_ulong)),
            ctypes.POINTER(ctypes.c_uint),
        ]
        self.lib.XQueryTree.restype = ctypes.c_int
        self.lib.XGetWindowAttributes.argtypes = [
            ctypes.c_void_p,
            ctypes.c_ulong,
            ctypes.POINTER(XWindowAttributes),
        ]
        self.lib.XGetWindowAttributes.restype = ctypes.c_int
        self.lib.XGetWindowProperty.argtypes = [
            ctypes.c_void_p,
            ctypes.c_ulong,
            ctypes.c_ulong,
            ctypes.c_long,
            ctypes.c_long,
            ctypes.c_int,
            ctypes.c_ulong,
            ctypes.POINTER(ctypes.c_ulong),
            ctypes.POINTER(ctypes.c_int),
            ctypes.POINTER(ctypes.c_ulong),
            ctypes.POINTER(ctypes.c_ulong),
            ctypes.POINTER(ctypes.POINTER(ctypes.c_ubyte)),
        ]
        self.lib.XGetWindowProperty.restype = ctypes.c_int
        self.lib.XMoveWindow.argtypes = [
            ctypes.c_void_p,
            ctypes.c_ulong,
            ctypes.c_int,
            ctypes.c_int,
        ]
        self.lib.XMoveWindow.restype = ctypes.c_int
        self.lib.XSelectInput.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_long]
        self.lib.XSelectInput.restype = ctypes.c_int
        self.lib.XPending.argtypes = [ctypes.c_void_p]
        self.lib.XPending.restype = ctypes.c_int
        self.lib.XNextEvent.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
        self.lib.XNextEvent.restype = ctypes.c_int
        self.lib.XConnectionNumber.argtypes = [ctypes.c_void_p]
        self.lib.XConnectionNumber.restype = ctypes.c_int
        self.lib.XFlush.argtypes = [ctypes.c_void_p]
        self.lib.XFlush.restype = ctypes.c_int
        self.lib.XFree.argtypes = [ctypes.c_void_p]
        self.lib.XFree.restype = ctypes.c_int
        self.lib.XCloseDisplay.argtypes = [ctypes.c_void_p]
        self.lib.XCloseDisplay.restype = ctypes.c_int
        self.lib.XSetErrorHandler.argtypes = [self.ERROR_HANDLER]
        self.lib.XSetErrorHandler.restype = self.ERROR_HANDLER

    @staticmethod
    def _load_xext() -> ctypes.CDLL | None:
        xext_name = ctypes.util.find_library("Xext") or "libXext.so.6"
        try:
            xext = ctypes.CDLL(xext_name)
        except OSError:
            return None
        xext.XShapeGetRectangles.argtypes = [
            ctypes.c_void_p,
            ctypes.c_ulong,
            ctypes.c_int,
            ctypes.POINTER(ctypes.c_int),
            ctypes.POINTER(ctypes.c_int),
        ]
        xext.XShapeGetRectangles.restype = ctypes.POINTER(XRectangle)
        return xext

    def atom(self, name: str) -> int:
        return int(self.lib.XInternAtom(self.display, name.encode(), 0))

    def _get_property(
        self, window: int, prop_atom: int, length: int
    ) -> tuple[int, int, int, ctypes.POINTER(ctypes.c_ubyte)]:
        actual_type = ctypes.c_ulong()
        actual_format = ctypes.c_int()
        item_count = ctypes.c_ulong()
        bytes_after = ctypes.c_ulong()
        data = ctypes.POINTER(ctypes.c_ubyte)()
        status = self.lib.XGetWindowProperty(
            self.display,
            window,
            prop_atom,
            0,
            length,
            0,
            0,
            ctypes.byref(actual_type),
            ctypes.byref(actual_format),
            ctypes.byref(item_count),
            ctypes.byref(bytes_after),
            ctypes.byref(data),
        )
        if status != 0:
            if data:
                self.lib.XFree(data)
            return 0, 0, 0, ctypes.POINTER(ctypes.c_ubyte)()
        return actual_type.value, actual_format.value, item_count.value, data

    def query_children(self, window: int) -> list[int]:
        root_ret = ctypes.c_ulong()
        parent_ret = ctypes.c_ulong()
        children_ptr = ctypes.POINTER(ctypes.c_ulong)()
        nchildren = ctypes.c_uint()
        ok = self.lib.XQueryTree(
            self.display,
            window,
            ctypes.byref(root_ret),
            ctypes.byref(parent_ret),
            ctypes.byref(children_ptr),
            ctypes.byref(nchildren),
        )
        if not ok:
            if children_ptr:
                self.lib.XFree(children_ptr)
            return []
        try:
            if not children_ptr or nchildren.value == 0:
                return []
            return [int(children_ptr[i]) for i in range(nchildren.value)]
        finally:
            if children_ptr:
                self.lib.XFree(children_ptr)

    def get_window_geom(self, window: int) -> WindowGeom | None:
        attrs = XWindowAttributes()
        if not self.lib.XGetWindowAttributes(self.display, window, ctypes.byref(attrs)):
            return None
        return WindowGeom(
            x=int(attrs.x),
            y=int(attrs.y),
            width=int(attrs.width),
            height=int(attrs.height),
            map_state=int(attrs.map_state),
            override_redirect=bool(attrs.override_redirect),
        )

    def get_wm_class(self, window: int) -> tuple[bytes, bytes] | None:
        prop_type, prop_format, item_count, data = self._get_property(
            window, self.wm_class, 64
        )
        if prop_type == 0 or prop_format != 8 or not data:
            if data:
                self.lib.XFree(data)
            return None
        try:
            return parse_wm_class(ctypes.string_at(data, item_count))
        finally:
            self.lib.XFree(data)

    def get_window_opacity(self, window: int) -> int | None:
        prop_type, prop_format, item_count, data = self._get_property(
            window, self.window_opacity, 1
        )
        if prop_type != self.cardinal or prop_format != 32 or item_count < 1 or not data:
            if data:
                self.lib.XFree(data)
            return None
        try:
            values = ctypes.cast(data, ctypes.POINTER(ctypes.c_ulong))
            return int(values[0])
        finally:
            self.lib.XFree(data)

    def has_xembed_info(self, window: int) -> bool:
        prop_type, _prop_format, _item_count, data = self._get_property(
            window, self.xembed_info, 2
        )
        if data:
            self.lib.XFree(data)
        return prop_type != 0

    def get_wine_prefix(self, window: int) -> bytes | None:
        prop_type, prop_format, item_count, data = self._get_property(
            window, self.wine_prefix, 256
        )
        if prop_type == 0 or prop_format != 8 or not data:
            if data:
                self.lib.XFree(data)
            return None
        try:
            return ctypes.string_at(data, item_count)
        finally:
            self.lib.XFree(data)

    def has_empty_input_shape(self, window: int) -> bool | None:
        if self.xext is None:
            return True
        count = ctypes.c_int(-1)
        ordering = ctypes.c_int(0)
        rects = self.xext.XShapeGetRectangles(
            self.display,
            window,
            SHAPE_INPUT,
            ctypes.byref(count),
            ctypes.byref(ordering),
        )
        if rects:
            self.lib.XFree(rects)
        if count.value < 0:
            return None
        return count.value == 0

    def move_window(self, window: int, x: int, y: int) -> None:
        self.lib.XMoveWindow(self.display, window, x, y)
        self.lib.XFlush(self.display)

    def wait_events(self, timeout: float) -> list[SubstructureEvent]:
        events: list[SubstructureEvent] = []
        if self.lib.XPending(self.display) == 0:
            wait_seconds = max(0.0, timeout)
            try:
                readable, _, _ = select.select([self.fd], [], [], wait_seconds)
            except InterruptedError:
                return events
            if not readable:
                return events

        ev = XEvent()
        while self.lib.XPending(self.display) > 0:
            self.lib.XNextEvent(self.display, ctypes.byref(ev))
            if ev.type == EVENT_CONFIGURE_NOTIFY:
                cfg = ev.xconfigure
                events.append(
                    SubstructureEvent(
                        kind="configure",
                        window=int(cfg.window),
                        x=int(cfg.x),
                        y=int(cfg.y),
                        width=int(cfg.width),
                        height=int(cfg.height),
                        override_redirect=bool(cfg.override_redirect),
                    )
                )
            elif ev.type == EVENT_MAP_NOTIFY:
                mp = ev.xmap
                events.append(
                    SubstructureEvent(
                        kind="map",
                        window=int(mp.window),
                        override_redirect=bool(mp.override_redirect),
                    )
                )
            elif ev.type == EVENT_REPARENT_NOTIFY:
                rp = ev.xreparent
                events.append(
                    SubstructureEvent(
                        kind="reparent",
                        window=int(rp.window),
                        parent=int(rp.parent),
                        override_redirect=bool(rp.override_redirect),
                    )
                )
            elif ev.type == EVENT_DESTROY_NOTIFY:
                events.append(
                    SubstructureEvent(
                        kind="destroy",
                        window=int(ev.xdestroywindow.window),
                    )
                )
        return events

    def close(self) -> None:
        if self.display:
            self.lib.XCloseDisplay(self.display)
            self.display = None


class TrayContainerWatcher:
    def __init__(
        self,
        x11: X11Backend,
        *,
        park_delay: float = PARK_DELAY_SECONDS,
        shape_retry_delay: float = SHAPE_RETRY_SECONDS,
        clock=time.monotonic,
        logger=None,
    ) -> None:
        self.x11 = x11
        self.park_delay = park_delay
        self.shape_retry_delay = shape_retry_delay
        self.clock = clock
        self.logger = logger or self._default_log
        self.known_containers: set[int] = set()
        # window -> (deadline_monotonic, shape_retry_count)
        self.pending: dict[int, tuple[float, int]] = {}

    @staticmethod
    def _default_log(message: str) -> None:
        timestamp = datetime.now().astimezone().isoformat(timespec="milliseconds")
        print(f"{timestamp} tray-container-parker: {message}", flush=True)

    def is_wecom_tray_container(
        self, window: int, geom: WindowGeom | None = None
    ) -> bool:
        if geom is None:
            geom = self.x11.get_window_geom(window)
        if geom is None:
            return False
        if (
            geom.map_state != IS_VIEWABLE
            or not geom.override_redirect
            or not is_container_size(geom.width, geom.height)
        ):
            return False
        # xembedsniproxy 托盘容器本身无 WM_CLASS 且不透明度固定为 0，与企微自有弹窗区分。
        if self.x11.get_wm_class(window) is not None:
            return False
        if self.x11.get_window_opacity(window) != 0:
            return False
        for child in self.x11.query_children(window):
            if not self.x11.has_xembed_info(child):
                continue
            if is_wecom_tray_icon_identity(
                self.x11.get_wm_class(child), self.x11.get_wine_prefix(child)
            ):
                return True
        return False

    def _schedule_park(self, window: int, delay: float) -> None:
        deadline = self.clock() + delay
        existing = self.pending.get(window)
        if existing is None or deadline > existing[0]:
            self.pending[window] = (deadline, 0)

    def _try_park_now(self, window: int, retry_count: int = 0) -> bool:
        geom = self.x11.get_window_geom(window)
        if not self.is_wecom_tray_container(window, geom):
            self.known_containers.discard(window)
            self.pending.pop(window, None)
            return False
        assert geom is not None
        if is_parked(geom.x, geom.y, geom.width, geom.height):
            self.pending.pop(window, None)
            return False

        shape_empty = self.x11.has_empty_input_shape(window)
        if shape_empty is None:
            self.pending.pop(window, None)
            return False
        if not shape_empty:
            # xembedsniproxy 正在转发点击（ShapeInput 非空），延后复核避免打断事件转发。
            if retry_count < MAX_SHAPE_RETRIES:
                self.pending[window] = (
                    self.clock() + self.shape_retry_delay,
                    retry_count + 1,
                )
            else:
                self.pending.pop(window, None)
            return False

        self.x11.move_window(window, PARK_X, PARK_Y)
        self.pending.pop(window, None)
        self.logger(
            f"parked window=0x{window:x} from=({geom.x},{geom.y}) to=({PARK_X},{PARK_Y})"
        )
        return True

    def scan_all(self, *, immediate: bool = True) -> int:
        parked = 0
        current_containers: set[int] = set()
        for window in self.x11.query_children(self.x11.root):
            geom = self.x11.get_window_geom(window)
            if geom is None:
                continue
            if not self.is_wecom_tray_container(window, geom):
                continue
            current_containers.add(window)
            if is_parked(geom.x, geom.y, geom.width, geom.height):
                self.pending.pop(window, None)
                continue
            if immediate:
                if self._try_park_now(window):
                    parked += 1
            else:
                self._schedule_park(window, self.park_delay)
        self.known_containers = current_containers
        for stale in list(self.pending):
            if stale not in current_containers:
                self.pending.pop(stale, None)
        return parked

    def handle_event(self, event: SubstructureEvent) -> None:
        if event.kind == "destroy":
            self.known_containers.discard(event.window)
            self.pending.pop(event.window, None)
            return

        if event.kind == "configure":
            window = event.window
            # 快速过滤绝大部分无关 X11 窗口（主窗口、弹窗等），避免多余属性往返。
            if window not in self.known_containers:
                if not event.override_redirect or not is_container_size(
                    event.width, event.height
                ):
                    return
                if not self.is_wecom_tray_container(window):
                    return
                self.known_containers.add(window)
            if is_parked(event.x, event.y, event.width, event.height):
                self.pending.pop(window, None)
                return
            self._schedule_park(window, self.park_delay)
            return

        if event.kind == "map":
            if not event.override_redirect:
                return
            if self.is_wecom_tray_container(event.window):
                self.known_containers.add(event.window)
                self._schedule_park(event.window, self.park_delay)
            return

        if event.kind == "reparent":
            parent = event.parent
            if parent == 0 or parent == self.x11.root:
                return
            if self.is_wecom_tray_container(parent):
                self.known_containers.add(parent)
                self._schedule_park(parent, self.park_delay)

    def flush_due(self) -> int:
        now = self.clock()
        parked = 0
        for window, (deadline, retries) in list(self.pending.items()):
            if deadline <= now:
                if self._try_park_now(window, retries):
                    parked += 1
        return parked

    def next_timeout(self, fallback_interval: float) -> float:
        if not self.pending:
            return fallback_interval
        earliest = min(deadline for deadline, _retries in self.pending.values())
        return max(0.0, min(fallback_interval, earliest - self.clock()))


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--once", action="store_true")
    args = parser.parse_args()

    stopping = False

    def _stop(_signum: int, _frame: object) -> None:
        nonlocal stopping
        stopping = True

    signal.signal(signal.SIGTERM, _stop)
    signal.signal(signal.SIGINT, _stop)

    x11 = X11()
    watcher = TrayContainerWatcher(x11)
    try:
        watcher.scan_all(immediate=True)
        if args.once:
            # 若恰好撞上点击瞬间，短暂等待 ShapeInput 清空后再归位一次。
            while watcher.pending and not stopping:
                time.sleep(watcher.next_timeout(SHAPE_RETRY_SECONDS))
                watcher.flush_due()
            return 0

        last_rescan = time.monotonic()
        while not stopping:
            now = time.monotonic()
            rescan_remaining = max(
                0.0, FALLBACK_RESCAN_INTERVAL_SECONDS - (now - last_rescan)
            )
            timeout = watcher.next_timeout(rescan_remaining)
            events = x11.wait_events(timeout)
            for event in events:
                watcher.handle_event(event)
            watcher.flush_due()
            now = time.monotonic()
            if not watcher.pending and now - last_rescan >= FALLBACK_RESCAN_INTERVAL_SECONDS:
                watcher.scan_all(immediate=True)
                last_rescan = now
    finally:
        x11.close()
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, RuntimeError) as error:
        print(f"企业微信托盘容器归位助手退出：{error}", file=sys.stderr)
        raise SystemExit(69) from error
