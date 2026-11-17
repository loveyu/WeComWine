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

printf '用户级集成安装和顶栏服务启用测试通过。\n'
