#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
PROJECT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"
TEST_ROOT="$(mktemp -d)"

cleanup() {
    rm -rf -- "${TEST_ROOT}"
}
trap cleanup EXIT

PYTHONDONTWRITEBYTECODE=1 python3 - "${PROJECT_DIR}/scripts/park-wecom-tray-container.py" <<'PY'
from dataclasses import replace
import importlib.util
from pathlib import Path
import sys

spec = importlib.util.spec_from_file_location("park_tray", Path(sys.argv[1]))
assert spec and spec.loader
mod = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = mod
spec.loader.exec_module(mod)


class FakeClock:
    def __init__(self, now: float = 100.0) -> None:
        self.now = now

    def __call__(self) -> float:
        return self.now

    def advance(self, delta: float) -> None:
        self.now += delta


class FakeX11:
    def __init__(self) -> None:
        self.root = 0x35C
        self.children: dict[int, list[int]] = {self.root: []}
        self.geoms: dict[int, mod.WindowGeom] = {}
        self.wm_classes: dict[int, tuple[bytes, bytes] | None] = {}
        self.opacities: dict[int, int | None] = {}
        self.xembed: set[int] = set()
        self.prefixes: dict[int, bytes | None] = {}
        self.input_empty: dict[int, bool | None] = {}
        self.moves: list[tuple[int, int, int]] = []

    def add_window(
        self,
        wid: int,
        *,
        parent: int | None = None,
        x: int = 0,
        y: int = 0,
        width: int = 32,
        height: int = 32,
        map_state: int = mod.IS_VIEWABLE,
        override_redirect: bool = True,
        wm_class: tuple[bytes, bytes] | None = None,
        opacity: int | None = None,
        xembed: bool = False,
        wine_prefix: bytes | None = None,
        input_empty: bool | None = True,
    ) -> None:
        parent_id = self.root if parent is None else parent
        self.children.setdefault(parent_id, [])
        if wid not in self.children[parent_id]:
            self.children[parent_id].append(wid)
        self.children.setdefault(wid, [])
        self.geoms[wid] = mod.WindowGeom(x, y, width, height, map_state, override_redirect)
        self.wm_classes[wid] = wm_class
        self.opacities[wid] = opacity
        if xembed:
            self.xembed.add(wid)
        self.prefixes[wid] = wine_prefix
        self.input_empty[wid] = input_empty

    def query_children(self, window: int) -> list[int]:
        return list(self.children.get(window, []))

    def get_window_geom(self, window: int) -> mod.WindowGeom | None:
        return self.geoms.get(window)

    def get_wm_class(self, window: int) -> tuple[bytes, bytes] | None:
        return self.wm_classes.get(window)

    def get_window_opacity(self, window: int) -> int | None:
        return self.opacities.get(window)

    def has_xembed_info(self, window: int) -> bool:
        return window in self.xembed

    def get_wine_prefix(self, window: int) -> bytes | None:
        return self.prefixes.get(window)

    def has_empty_input_shape(self, window: int) -> bool | None:
        return self.input_empty.get(window, True)

    def move_window(self, window: int, x: int, y: int) -> None:
        self.moves.append((window, x, y))
        geom = self.geoms[window]
        self.geoms[window] = replace(geom, x=x, y=y)

    def wait_events(self, timeout: float) -> list[mod.SubstructureEvent]:
        return []

    def close(self) -> None:
        pass


# 1. 身份识别与屏幕外判定
assert mod.parse_wm_class(b"explorer.exe\0com.qq.weixin.work.deepin\0") == (
    b"explorer.exe",
    b"com.qq.weixin.work.deepin",
)
assert mod.is_wecom_tray_icon_identity(
    (b"explorer.exe", b"com.qq.weixin.work.deepin"), None
)
assert mod.is_wecom_tray_icon_identity(
    (b"explorer.exe", b"wine"), b"/var/data/wine-wecom-deepin"
)
assert not mod.is_wecom_tray_icon_identity(
    (b"explorer.exe", b"wine"), b"/var/data/other-wine-app"
)
assert not mod.is_wecom_tray_icon_identity((b"wxwork.exe", b"com.qq.weixin.work.deepin"), None)
assert mod.is_parked(mod.PARK_X, mod.PARK_Y, 32, 32)
assert not mod.is_parked(2881, 2110, 32, 32)
assert not mod.is_parked(0, 0, 32, 32)
assert not mod.is_parked(-20, -20, 32, 32)

# 2. 初始扫描仅归位企业微信的 xembedsniproxy 容器，不触碰其他 Wine/非透明/企微自有弹窗
x11 = FakeX11()
clock = FakeClock()
logs: list[str] = []

# 目标容器：企业微信 Deepin 托盘容器停在任务栏上方
x11.add_window(0xA00009, x=2881, y=2110, width=32, height=32, opacity=0)
x11.add_window(
    0x2E0000E,
    parent=0xA00009,
    width=28,
    height=28,
    override_redirect=False,
    wm_class=(b"explorer.exe", b"com.qq.weixin.work.deepin"),
    xembed=True,
)
# 其他 Wine 应用托盘容器（绝不应移动）
x11.add_window(0xA00010, x=2950, y=2110, width=32, height=32, opacity=0)
x11.add_window(
    0x2F0000E,
    parent=0xA00010,
    width=28,
    height=28,
    override_redirect=False,
    wm_class=(b"explorer.exe", b"wine"),
    wine_prefix=b"/home/user/.wine-other",
    xembed=True,
)
# 企业微信自有 override-redirect 窗口（有 WM_CLASS，绝不应移动）
x11.add_window(
    0x3A00379,
    x=100,
    y=100,
    width=40,
    height=27,
    wm_class=(b"wxwork.exe", b"com.qq.weixin.work.deepin"),
    opacity=0,
)

watcher = mod.TrayContainerWatcher(x11, clock=clock, logger=logs.append)
assert watcher.scan_all(immediate=True) == 1
assert x11.moves == [(0xA00009, mod.PARK_X, mod.PARK_Y)]
assert watcher.scan_all(immediate=True) == 0
assert len(x11.moves) == 1

# 3. 点击触发 ConfigureNotify -> 等待点击延迟与 ShapeInput 清空后再归位
x11.geoms[0xA00009] = replace(x11.geoms[0xA00009], x=2896, y=2110)
x11.input_empty[0xA00009] = False  # 模拟 xembedsniproxy 正处于点击转发中
watcher.handle_event(
    mod.SubstructureEvent(
        kind="configure",
        window=0xA00009,
        x=2896,
        y=2110,
        width=32,
        height=32,
        override_redirect=True,
    )
)
assert 0xA00009 in watcher.pending
clock.advance(mod.PARK_DELAY_SECONDS + 0.01)
assert watcher.flush_due() == 0
assert len(x11.moves) == 1  # ShapeInput 非空时不得抢跑移走
assert 0xA00009 in watcher.pending

# ShapeInput 清空后在重试到达时归位
x11.input_empty[0xA00009] = True
clock.advance(mod.SHAPE_RETRY_SECONDS + 0.01)
assert watcher.flush_due() == 1
assert x11.moves[-1] == (0xA00009, mod.PARK_X, mod.PARK_Y)
assert not watcher.pending

# 自身 XMoveWindow 回声 ConfigureNotify 必须被直接忽略，不形成死循环
watcher.handle_event(
    mod.SubstructureEvent(
        kind="configure",
        window=0xA00009,
        x=mod.PARK_X,
        y=mod.PARK_Y,
        width=32,
        height=32,
        override_redirect=True,
    )
)
assert not watcher.pending

# 4. 新容器经 ReparentNotify 出现时应能自动发现并归位，DestroyNotify 后清理状态
x11.add_window(0xB00009, x=0, y=0, width=32, height=32, opacity=0)
x11.add_window(
    0x4E0000E,
    parent=0xB00009,
    width=28,
    height=28,
    override_redirect=False,
    wm_class=(b"explorer.exe", b"wine"),
    wine_prefix=b"/var/data/wine-wecom",
    xembed=True,
)
watcher.handle_event(
    mod.SubstructureEvent(kind="reparent", window=0x4E0000E, parent=0xB00009)
)
assert 0xB00009 in watcher.known_containers
clock.advance(mod.PARK_DELAY_SECONDS + 0.01)
assert watcher.flush_due() == 1
assert x11.moves[-1] == (0xB00009, mod.PARK_X, mod.PARK_Y)

watcher.handle_event(mod.SubstructureEvent(kind="destroy", window=0xB00009))
assert 0xB00009 not in watcher.known_containers

# 5. ShapeInput 长期保持非空时应在重试上限后放弃，避免忙等
x11.geoms[0xA00009] = replace(x11.geoms[0xA00009], x=2896, y=2110)
x11.input_empty[0xA00009] = False
watcher.handle_event(
    mod.SubstructureEvent(
        kind="configure",
        window=0xA00009,
        x=2896,
        y=2110,
        width=32,
        height=32,
        override_redirect=True,
    )
)
clock.advance(mod.PARK_DELAY_SECONDS + 0.01)
for _ in range(mod.MAX_SHAPE_RETRIES + 2):
    watcher.flush_due()
    clock.advance(mod.SHAPE_RETRY_SECONDS + 0.01)
assert 0xA00009 not in watcher.pending
assert len(x11.moves) == 3
PY

# 包装脚本在非 Wayland 会话下应静默退出 0，不常驻也不报错。
mock_bin="${TEST_ROOT}/bin"
mkdir -p "${mock_bin}" "${TEST_ROOT}/runtime"
chmod 0700 "${TEST_ROOT}/runtime"
cat > "${mock_bin}/systemctl" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "${mock_bin}/systemctl"

env -i PATH="${mock_bin}:/usr/bin:/bin" \
    HOME="${TEST_ROOT}" \
    XDG_RUNTIME_DIR="${TEST_ROOT}/runtime" \
    XDG_STATE_HOME="${TEST_ROOT}/state" \
    XDG_SESSION_TYPE=x11 \
    DISPLAY=:99 \
    bash "${PROJECT_DIR}/scripts/park-wecom-tray-container.sh"

# Wayland 会话下缺少 python3 时应按约定退出 69，便于宿主集成服务停止反复拉起。
narrow_bin="${TEST_ROOT}/narrow-bin"
mkdir -p "${narrow_bin}"
for cmd in bash dirname flock mkdir printf; do
    ln -s "$(command -v "${cmd}")" "${narrow_bin}/${cmd}"
done
status=0
env -i PATH="${narrow_bin}" \
    HOME="${TEST_ROOT}" \
    XDG_RUNTIME_DIR="${TEST_ROOT}/runtime" \
    XDG_STATE_HOME="${TEST_ROOT}/state" \
    XDG_SESSION_TYPE=wayland \
    WAYLAND_DISPLAY=wayland-0 \
    DISPLAY=:99 \
    bash "${PROJECT_DIR}/scripts/park-wecom-tray-container.sh" \
    > "${TEST_ROOT}/missing-py.log" 2>&1 || status=$?
[[ "${status}" == 69 ]]
grep -Fq '宿主缺少 python3' "${TEST_ROOT}/missing-py.log"

printf '企业微信托盘容器归位测试通过。\n'
