#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
PROJECT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"
TEST_ROOT="$(mktemp -d)"

cleanup() {
    rm -rf -- "${TEST_ROOT}"
}
trap cleanup EXIT

application_dir="${TEST_ROOT}/data/applications"
stale_desktop="${application_dir}/io.github.loveyu.WeComWine.Deepin.desktop"
install -d "${application_dir}"
cp "${PROJECT_DIR}/desktop/io.github.loveyu.WeComWine.Deepin.desktop" \
    "${stale_desktop}"
printf '%s\n' 'X-Flatpak=io.github.loveyu.WeComWine.Deepin' >> "${stale_desktop}"
sed -i 's|^Exec=.*|Exec=/usr/bin/flatpak run --branch=stable-25.08 io.github.loveyu.WeComWine.Deepin|' \
    "${stale_desktop}"

XDG_DATA_HOME="${TEST_ROOT}/data" \
XDG_STATE_HOME="${TEST_ROOT}/state" \
WECOM_PROJECT_DIR="${PROJECT_DIR}" \
    bash "${PROJECT_DIR}/scripts/install-user-integration.sh" \
    > "${TEST_ROOT}/install.log"

[[ ! -e "${stale_desktop}" ]]
grep -Fq '已移除覆盖 Flatpak 导出项的旧 Deepin 桌面入口。' \
    "${TEST_ROOT}/install.log"
[[ -f "${application_dir}/io.github.loveyu.WeComWine.desktop" ]]

custom_desktop="${application_dir}/io.github.loveyu.WeComWine.Deepin.desktop"
printf '%s\n' \
    '[Desktop Entry]' \
    'Type=Application' \
    'Name=User-defined launcher' \
    'Exec=/usr/bin/true' > "${custom_desktop}"

XDG_DATA_HOME="${TEST_ROOT}/data" \
XDG_STATE_HOME="${TEST_ROOT}/state" \
WECOM_PROJECT_DIR="${PROJECT_DIR}" \
    bash "${PROJECT_DIR}/scripts/install-user-integration.sh" \
    > "${TEST_ROOT}/install-custom.log"

grep -Fq 'Name=User-defined launcher' "${custom_desktop}"

# Installing the host integration must cover direct Flatpak launches without
# starting the application target or requiring another login.
mock_bin="${TEST_ROOT}/bin"
install -d "${mock_bin}"
cat > "${mock_bin}/systemctl" <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail
[[ -f "${XDG_CONFIG_HOME}/systemd/user/wecom-flatpak-poc-window-integration.service" ]]
printf '%s\n' "$*" >> "${MOCK_SYSTEMCTL_LOG}"
EOF
chmod +x "${mock_bin}/systemctl"

run_install() {
    XDG_DATA_HOME="${TEST_ROOT}/installed/data" \
    XDG_CONFIG_HOME="${TEST_ROOT}/installed/config" \
    XDG_STATE_HOME="${TEST_ROOT}/installed/state" \
    WECOM_INSTALL_ROOT="${TEST_ROOT}/installed/project" \
    WECOM_SKIP_SYSTEMD_RELOAD="$1" \
    MOCK_SYSTEMCTL_LOG="${TEST_ROOT}/systemctl.log" \
    PATH="${mock_bin}:${PATH}" \
        bash "${PROJECT_DIR}/scripts/install-user.sh" \
        > "${TEST_ROOT}/install-user.log"
}

run_install 0
grep -Fxq -- '--user daemon-reload' "${TEST_ROOT}/systemctl.log"
grep -Fxq -- '--user enable --now wecom-flatpak-poc-window-integration.service wecom-flatpak-poc-host-integration.service' \
    "${TEST_ROOT}/systemctl.log"
[[ -f "${TEST_ROOT}/installed/project/.installed-files.json" ]]

rm -f -- "${TEST_ROOT}/systemctl.log"
run_install 1
[[ ! -e "${TEST_ROOT}/systemctl.log" ]]

# 不含旧规则时，即使缺少 kwriteconfig6/kreadconfig6 也应直接跳过并退出 0。
kwin_cfg="${TEST_ROOT}/kwin-clean/kwinrulesrc"
mkdir -p "$(dirname -- "${kwin_cfg}")"
printf '[General]\ncount=0\n' > "${kwin_cfg}"
narrow_bin="${TEST_ROOT}/narrow-bin"
mkdir -p "${narrow_bin}"
for cmd in bash grep; do
    ln -s "$(command -v "${cmd}")" "${narrow_bin}/${cmd}"
done
PATH="${narrow_bin}" XDG_CONFIG_HOME="${TEST_ROOT}/kwin-clean" \
    bash "${PROJECT_DIR}/scripts/remove-stale-kwin-rule.sh"

# KWin 焦点规则管理脚本应幂等安装（仅写 fsplevel，不写边框规则）并可完整移除。
if command -v kreadconfig6 >/dev/null 2>&1 && command -v kwriteconfig6 >/dev/null 2>&1; then
    kwin_focus_dir="${TEST_ROOT}/kwin-focus"
    mkdir -p "${kwin_focus_dir}"
    XDG_CONFIG_HOME="${kwin_focus_dir}" \
    XDG_STATE_HOME="${TEST_ROOT}/kwin-state" \
    WECOM_SKIP_KWIN_RECONFIGURE=1 \
        bash "${PROJECT_DIR}/scripts/manage-wecom-kwin-focus-rule.sh" --install >/dev/null
    grep -Fq '[wecom-wine-allow-focus]' "${kwin_focus_dir}/kwinrulesrc"
    grep -Fq 'fsplevel=0' "${kwin_focus_dir}/kwinrulesrc"
    if grep -Fq 'noborder' "${kwin_focus_dir}/kwinrulesrc"; then
        printf 'KWin 焦点规则绝不应写入边框属性\n' >&2
        exit 1
    fi
    # 重复执行应保持幂等无报错
    XDG_CONFIG_HOME="${kwin_focus_dir}" \
    XDG_STATE_HOME="${TEST_ROOT}/kwin-state" \
    WECOM_SKIP_KWIN_RECONFIGURE=1 \
        bash "${PROJECT_DIR}/scripts/manage-wecom-kwin-focus-rule.sh" --install >/dev/null
    XDG_CONFIG_HOME="${kwin_focus_dir}" \
    XDG_STATE_HOME="${TEST_ROOT}/kwin-state" \
    WECOM_SKIP_KWIN_RECONFIGURE=1 \
        bash "${PROJECT_DIR}/scripts/manage-wecom-kwin-focus-rule.sh" --remove >/dev/null
    if grep -Fq 'wecom-wine-allow-focus' "${kwin_focus_dir}/kwinrulesrc"; then
        printf '卸载后不应残留 KWin 焦点规则\n' >&2
        exit 1
    fi

    # remove-stale-kwin-rule.sh 应尊重自定义 XDG_CONFIG_HOME，只移除旧边框规则并保留用户规则。
    kwin_stale_dir="${TEST_ROOT}/kwin-stale"
    mkdir -p "${kwin_stale_dir}"
    cat > "${kwin_stale_dir}/kwinrulesrc" <<'EOF'
[General]
count=2
rules=keep-user-rule,wecom-wine-system-frame

[keep-user-rule]
Description=User rule

[wecom-wine-system-frame]
Description=Old WeCom frame rule
noborder=false
noborderrule=2
EOF
    XDG_CONFIG_HOME="${kwin_stale_dir}" \
    XDG_STATE_HOME="${TEST_ROOT}/kwin-stale-state" \
    WECOM_SKIP_KWIN_RECONFIGURE=1 \
        bash "${PROJECT_DIR}/scripts/remove-stale-kwin-rule.sh" >/dev/null
    if grep -Fq 'wecom-wine-system-frame' "${kwin_stale_dir}/kwinrulesrc"; then
        printf '旧 KWin 系统边框规则未被清理\n' >&2
        exit 1
    fi
    grep -Fq 'keep-user-rule' "${kwin_stale_dir}/kwinrulesrc"
fi

# CEF 补丁脚本应安全跳过 0 字节文件，并对合法布局完成原子补丁与快速路径复用。
cef_root="${TEST_ROOT}/cef-wxwork"
cef_status="${TEST_ROOT}/cef.status"
mkdir -p "${cef_root}/5.0.7.6005/compatible_web"
: > "${cef_root}/5.0.7.6005/compatible_web/libcef.dll"
WECOM_CEF_STANDALONE=1 WECOM_CEF_ROOT="${cef_root}" WECOM_CEF_STATUS_FILE="${cef_status}" \
    bash "${PROJECT_DIR}/scripts/patch-wecom-cef.sh" 2>/dev/null
grep -Fq 'stage=unsupported' "${cef_status}"

python3 - "${cef_root}/5.0.7.6005/compatible_web/libcef.dll" <<'PY'
import sys
# 构造 38 字节目标指令序列，带前后填充
payload = (
    b"\x00" * 64
    + b"\x68\x01\x02\x03\x04\xff\x15\x10\x20\x30\x40\x85\xc0\x0f\x84\x05\x00\x00\x00"
    + b"\x83\xbd\x2c\xff\xff\xff\x04"
    + b"\x0f\x85\x11\x22\x33\x44"
    + b"\xff\x15\xaa\xbb\xcc\xdd"
    + b"\x00" * 64
)
with open(sys.argv[1], "wb") as fh:
    fh.write(payload)
PY
WECOM_CEF_STANDALONE=1 WECOM_CEF_ROOT="${cef_root}" WECOM_CEF_STATUS_FILE="${cef_status}" \
    bash "${PROJECT_DIR}/scripts/patch-wecom-cef.sh" > "${TEST_ROOT}/cef1.log"
grep -Fq 'stage=patched' "${cef_status}"
# 二次运行命中快速路径，无新输出且状态仍为 patched
WECOM_CEF_STANDALONE=1 WECOM_CEF_ROOT="${cef_root}" WECOM_CEF_STATUS_FILE="${cef_status}" \
    bash "${PROJECT_DIR}/scripts/patch-wecom-cef.sh" > "${TEST_ROOT}/cef2.log"
[[ ! -s "${TEST_ROOT}/cef2.log" ]]

printf '用户级集成安装和顶栏服务启用测试通过。\n'
