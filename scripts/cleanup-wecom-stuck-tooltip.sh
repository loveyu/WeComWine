#!/usr/bin/env bash

set -Eeuo pipefail

# 精准清理企业微信残留在主屏边缘的极小无标题 tooltip 白框（约 27x18 逻辑像素），
# 避免挡住其他应用的右上角按钮点击。仅在 KDE KWin 会话可用时执行。

qdbus_command=''
for candidate in qdbus6 qdbus; do
    if command -v "${candidate}" >/dev/null 2>&1; then
        qdbus_command="${candidate}"
        break
    fi
done
if [[ -z "${qdbus_command}" ]]; then
    exit 0
fi

if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]] && command -v systemctl >/dev/null 2>&1; then
    bus_addr="$(systemctl --user show-environment 2>/dev/null | \
        sed -n 's/^DBUS_SESSION_BUS_ADDRESS=//p' | head -n 1 || true)"
    [[ -n "${bus_addr}" ]] && export DBUS_SESSION_BUS_ADDRESS="${bus_addr}"
fi
[[ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]] || exit 0

script_name="wecomStuckTooltipCleanup"
script_file="$(mktemp "${TMPDIR:-/tmp}/wecom-tooltip-cleanup.XXXXXX.js")"
cleanup() {
    rm -f -- "${script_file}"
}
trap cleanup EXIT

cat > "${script_file}" <<'EOF'
for (const w of workspace.windowList()) {
    const cls = String(w.resourceClass || "").toLowerCase();
    if (cls !== "com.qq.weixin.work.deepin" && cls !== "wxwork.exe") {
        continue;
    }
    if (w.caption || w.normalWindow) {
        continue;
    }
    const g = w.frameGeometry;
    if (g && g.width > 1 && g.width < 60 && g.height > 1 && g.height < 60) {
        w.closeWindow();
    }
}
EOF

# 先卸载可能残留的同名旧脚本，避免 KWin 报脚本名冲突。
timeout 5s "${qdbus_command}" org.kde.KWin /Scripting \
    org.kde.kwin.Scripting.unloadScript "${script_name}" >/dev/null 2>&1 || true

script_id="$(timeout 5s "${qdbus_command}" org.kde.KWin /Scripting \
    org.kde.kwin.Scripting.loadScript "${script_file}" "${script_name}" 2>/dev/null || true)"
if [[ ! "${script_id}" =~ ^[0-9]+$ ]]; then
    exit 0
fi

timeout 5s "${qdbus_command}" org.kde.KWin "/Scripting/Script${script_id}" \
    org.kde.kwin.Script.run >/dev/null 2>&1 || true
timeout 5s "${qdbus_command}" org.kde.KWin /Scripting \
    org.kde.kwin.Scripting.unloadScript "${script_name}" >/dev/null 2>&1 || true
