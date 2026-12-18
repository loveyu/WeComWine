#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
PROJECT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"
test_root="$(mktemp -d)"
trap 'rm -rf -- "${test_root}"' EXIT

python3 -B - "${PROJECT_DIR}/scripts/bridge-wecom-image-clipboard.py" "${test_root}" <<'PY'
import importlib.util
import os
from pathlib import Path
import shutil
import struct
import sys
import zlib

module_path = Path(sys.argv[1])
test_root = Path(sys.argv[2])
spec = importlib.util.spec_from_file_location("bridge_mod", module_path)
assert spec is not None and spec.loader is not None
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)


def make_rgba_png(width: int, height: int) -> bytes:
    def chunk(tag: bytes, data: bytes) -> bytes:
        return (
            struct.pack(">I", len(data))
            + tag
            + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    row = b"\x00" + (b"\x00\x00\x00\x00" * (width // 2)) + (b"\xff\x00\x00\xff" * (width - width // 2))
    raw = row * height
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b"")


def make_bmp3(width: int, height: int) -> bytes:
    row_stride = (width * 3 + 3) & ~3
    img_size = row_stride * height
    bfh = struct.pack("<2sIHHI", b"BM", 54 + img_size, 0, 0, 54)
    bih = struct.pack("<IiiHHIIiiII", 40, width, height, 1, 24, 0, img_size, 2835, 2835, 0, 0)
    return bfh + bih + (b"\x11\x22\x33" * width + b"\x00" * (row_stride - width * 3)) * height


assert mod.select_image_mime(["text/html", "image/jpeg", "image/png"]) == "image/png"
assert mod.select_image_mime(["image/bmp"]) == "image/bmp"
assert mod.select_image_mime(["text/plain", "text/html"]) is None
assert mod.find_plain_text_mime(["text/html", "image/png"]) is None
assert mod.find_plain_text_mime(["text/plain;charset=utf-8", "image/png"]) == "text/plain;charset=utf-8"
assert mod.is_wine_mime_set(["image/bmp", "Wine Marshalled DataObject"])
assert not mod.is_wine_mime_set(["image/bmp", "image/png"])
assert mod.is_wine_cmdline(r"C:\windows\system32\explorer.exe /desktop")
assert not mod.is_wine_cmdline("/usr/bin/kwin_wayland --xwayland")

bmp_small = make_bmp3(12, 8)
assert mod.parse_bmp_dimensions(bmp_small) == (12, 8)
assert mod.parse_bmp_dimensions(bmp_small[:40]) is None

magick = shutil.which("magick")
if magick:
    converted = mod.convert_to_bmp3(make_rgba_png(16, 10), "image/png", magick)
    assert converted is not None
    bmp_bytes, w, h = converted
    assert (w, h) == (16, 10)
    assert mod.parse_bmp_dimensions(bmp_bytes) == (16, 10)


class FakeHost:
    def __init__(self) -> None:
        self.owns = False
        self.token = ""
        self.recent_wine = False
        self.published: list[tuple[str, dict[str, bytes]]] = []
        self.released = 0

    def query_state(self) -> tuple[bool, str, bool]:
        rw = self.recent_wine
        self.recent_wine = False
        return self.owns, self.token, rw

    def publish(self, token: str, mime_map: dict[str, bytes]) -> bool:
        self.owns = True
        self.token = token
        self.published.append((token, mime_map))
        return True

    def release(self) -> None:
        self.owns = False
        self.token = ""
        self.released += 1


class FakeSource:
    def __init__(self) -> None:
        self.mode = "wayland"
        self.types: list[str] | None = []
        self.data: dict[str, bytes] = {}

    def list_types(self) -> list[str] | None:
        return self.types

    def read_mime(self, mime: str, timeout: float = 5.0) -> bytes:
        return self.data.get(mime, b"")


host = FakeHost()
source = FakeSource()
status_file = test_root / "bridge.status"
bridge = mod.ImageClipboardBridge(host, source, magick or "/bin/false", status_file, 0.5)

# 1. Wayland BMP 图片直接透传托管（不依赖 magick）
bmp1 = make_bmp3(20, 10)
source.types = ["image/bmp"]
source.data = {"image/bmp": bmp1}
bridge.sync_once()
assert len(host.published) == 1
token1, targets1 = host.published[0]
assert targets1["image/bmp"] == bmp1
assert targets1[mod.MARKER_MIME] == token1.encode("ascii")

# 2. 自身回声（带当前 token）直接跳过，不重复发布
source.types = ["image/bmp", mod.MARKER_MIME]
source.data = {"image/bmp": bmp1, mod.MARKER_MIME: token1.encode("ascii")}
bridge.sync_once()
assert len(host.published) == 1

# 3. 新 Wayland 图片即使仍持有旧选区也能更新发布
bmp2 = make_bmp3(32, 16)
source.types = ["image/bmp"]
source.data = {"image/bmp": bmp2}
bridge.sync_once()
assert len(host.published) == 2

# 4. 复制纯文本时释放旧图片选区，不残留旧图，并同步刷新状态为 watching
source.types = ["text/plain;charset=utf-8"]
source.data = {"text/plain;charset=utf-8": b"hello"}
bridge.sync_once()
assert host.released == 1
assert not host.owns
assert "stage=watching" in status_file.read_text(encoding="utf-8")

# 5. 同时包含非空纯文本和图片时，优先保留文本不抢占
source.types = ["text/plain", "image/bmp"]
source.data = {"text/plain": b"cell-value", "image/bmp": bmp1}
bridge.sync_once()
assert len(host.published) == 2

# 6. Wine/企业微信自身写入的剪贴板不抢占
host.recent_wine = True
source.types = ["image/bmp"]
source.data = {"image/bmp": bmp1}
bridge.sync_once()
assert len(host.published) == 2

# 7. 若有 magick，PNG 桥接后同时保留 image/png 与 image/bmp
if magick:
    png_bytes = make_rgba_png(16, 12)
    source.types = ["text/html", "image/png"]
    source.data = {"image/png": png_bytes}
    bridge.sync_once()
    assert len(host.published) == 3
    _tok3, targets3 = host.published[2]
    assert targets3["image/png"] == png_bytes
    assert mod.parse_bmp_dimensions(targets3["image/bmp"]) == (16, 12)
    keys3 = list(targets3.keys())
    assert keys3.index("image/png") < keys3.index("image/bmp")

# 7b. XWayland 先发出 SelectionClear（owns 已为 False）后切回纯文本，状态仍应刷回 watching
source.types = ["image/bmp"]
source.data = {"image/bmp": bmp1}
bridge.sync_once()
assert "stage=bridged" in status_file.read_text(encoding="utf-8")
host.owns = False
source.types = ["text/plain;charset=utf-8"]
source.data = {"text/plain;charset=utf-8": b"after-selection-clear"}
bridge.sync_once()
assert "stage=watching" in status_file.read_text(encoding="utf-8")

# 8. 企业微信沙箱图片 URI 映射与安全边界校验
fake_home = test_root / "fake-home"
drive_c = fake_home / ".var/app/io.github.loveyu.WeComWine.Deepin/data/wine-wecom-deepin/drive_c"
host_docs = fake_home / "Documents"
img_dir = host_docs / "WXWork/Cache/Image/2026-12"
img_dir.mkdir(parents=True)
(drive_c / "users/u").mkdir(parents=True)
# 模拟 Wine 真实的 Documents -> ~/Documents 符号链接
(drive_c / "users/u/Documents").symlink_to(host_docs)
cached_png = img_dir / "pic (1).png"
cached_png.write_bytes(make_rgba_png(14, 9))
cached_bak = img_dir / "backup.bak"
cached_bak.write_bytes(b"not-an-image")
outside_png = test_root / "outside.png"
outside_png.write_bytes(make_rgba_png(4, 4))
escape_link = img_dir / "escape.png"
escape_link.symlink_to(outside_png)

uri_ok = b"file:///var/data/wine-wecom-deepin/dosdevices/c:/users/u/Documents/WXWork/Cache/Image/2026-12/pic%20(1).png\r\n"
resolved_ok = mod.resolve_wecom_sandbox_image_uri(uri_ok, home_dir=str(fake_home))
assert resolved_ok == (cached_png.resolve(), "image/png")

uri_traversal = b"file:///var/data/wine-wecom-deepin/dosdevices/c:/../../../../../../../etc/passwd\n"
assert mod.resolve_wecom_sandbox_image_uri(uri_traversal, home_dir=str(fake_home)) is None

uri_symlink = b"file:///var/data/wine-wecom-deepin/dosdevices/c:/users/u/Documents/WXWork/Cache/Image/2026-12/escape.png\n"
assert mod.resolve_wecom_sandbox_image_uri(uri_symlink, home_dir=str(fake_home)) is None

uri_non_img = b"file:///var/data/wine-wecom-deepin/dosdevices/c:/users/u/Documents/WXWork/Cache/Image/2026-12/backup.bak\n"
assert mod.resolve_wecom_sandbox_image_uri(uri_non_img, home_dir=str(fake_home)) is None

assert mod.resolve_wecom_sandbox_image_uri(uri_ok + uri_ok, home_dir=str(fake_home)) is None

# 8b. 企业微信复制图片（recent_wine=True + 沙箱 URI + 占位 text/plain + 残缺 image/bmp）反向桥接
if magick:
    old_home = os.environ.get("HOME")
    os.environ["HOME"] = str(fake_home)
    try:
        before_count = len(host.published)
        host.owns = False
        host.recent_wine = True
        source.types = ["text/plain;charset=utf-8", "text/uri-list", "image/bmp"]
        source.data = {
            "text/plain;charset=utf-8": b"[??]",
            "text/uri-list": uri_ok,
            "image/bmp": b"",
        }
        bridge.sync_once()
        assert len(host.published) == before_count + 1
        _tok_rev, targets_rev = host.published[-1]
        assert targets_rev["image/png"] == cached_png.read_bytes()
        assert mod.parse_bmp_dimensions(targets_rev["image/bmp"]) == (14, 9)
        keys_rev = list(targets_rev.keys())
        assert keys_rev.index("image/png") < keys_rev.index("image/bmp")
        status_text = status_file.read_text(encoding="utf-8")
        assert "stage=bridged" in status_text and "source=wecom-file:image/png" in status_text

        # 企业微信随后复制纯文本时，recent_wine=True 且无图片 URI，不抢占并刷回 watching
        host.owns = False
        host.recent_wine = True
        source.types = ["text/plain;charset=utf-8"]
        source.data = {"text/plain;charset=utf-8": b"chat-text"}
        bridge.sync_once()
        assert len(host.published) == before_count + 1
        assert "stage=watching" in status_file.read_text(encoding="utf-8")
    finally:
        if old_home is None:
            os.environ.pop("HOME", None)
        else:
            os.environ["HOME"] = old_home

# 9. 流式读取超限时立即中止子进程并返回非零退出码与空字节，不无界吃内存
rc_over, data_over = mod._read_bounded_stdout(
    [sys.executable, "-c", "import sys; sys.stdout.buffer.write(b'A' * 65536)"],
    max_bytes=1024,
    timeout=5.0,
)
assert rc_over != 0 and data_over == b""
rc_ok, data_ok = mod._read_bounded_stdout(
    [sys.executable, "-c", "import sys; sys.stdout.buffer.write(b'OK')"],
    max_bytes=1024,
    timeout=5.0,
)
assert rc_ok == 0 and data_ok == b"OK"
PY

# 宿主缺少必需命令时安全降级退出 0 并记录状态。
mkdir -p "${test_root}/empty-bin" "${test_root}/state"
ln -s "$(command -v bash)" "${test_root}/empty-bin/bash"
ln -s "$(command -v flock)" "${test_root}/empty-bin/flock"
ln -s "$(command -v mkdir)" "${test_root}/empty-bin/mkdir"
ln -s "$(command -v date)" "${test_root}/empty-bin/date"
ln -s "$(command -v dirname)" "${test_root}/empty-bin/dirname"
ln -s "$(command -v pwd)" "${test_root}/empty-bin/pwd"
PATH="${test_root}/empty-bin" \
WECOM_STATE_DIR="${test_root}/state" \
XDG_RUNTIME_DIR="${test_root}/state" \
DISPLAY=:test \
WAYLAND_DISPLAY=wayland-test \
XAUTHORITY=/test/xauth \
DBUS_SESSION_BUS_ADDRESS=unix:path=/test/bus \
    bash "${PROJECT_DIR}/scripts/bridge-wecom-image-clipboard.sh" > "${test_root}/degrade.log"
grep -Fq 'stage=unavailable' "${test_root}/state/image-clipboard-bridge.status"

printf '企业微信图片剪贴板桥接测试通过。\n'
