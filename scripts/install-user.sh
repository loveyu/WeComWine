#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
SOURCE_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"
XDG_DATA_HOME="${XDG_DATA_HOME:-${HOME}/.local/share}"
XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-${HOME}/.config}"
INSTALL_ROOT="${WECOM_INSTALL_ROOT:-${XDG_DATA_HOME}/wecom-wine-flatpak}"
SYSTEMD_USER_DIR="${XDG_CONFIG_HOME}/systemd/user"

install -d "${INSTALL_ROOT}" "${SYSTEMD_USER_DIR}"

if [[ "${WECOM_SKIP_SYSTEMD_RELOAD:-0}" != '1' ]]; then
    systemctl --user stop wecom-flatpak-poc-host-integration.service \
        wecom-flatpak-poc-window-integration.service 2>/dev/null || true
fi

for directory in desktop flatpak icons patches scripts systemd tests; do
    cp -a "${SOURCE_ROOT}/${directory}" "${INSTALL_ROOT}/"
done
install -d "${INSTALL_ROOT}/bin"
if [[ -f "${SOURCE_ROOT}/bin/inspect-wecom-shadow.exe" ]]; then
    install -m 0644 "${SOURCE_ROOT}/bin/inspect-wecom-shadow.exe" "${INSTALL_ROOT}/bin/"
elif command -v i686-w64-mingw32-gcc >/dev/null 2>&1; then
    i686-w64-mingw32-gcc -O2 -s -Wall -Wextra -Werror -Wl,--no-insert-timestamp \
        "${SOURCE_ROOT}/scripts/inspect-wecom-shadow.c" \
        -o "${INSTALL_ROOT}/bin/inspect-wecom-shadow.exe" -luser32
else
    rm -f -- "${INSTALL_ROOT}/bin/inspect-wecom-shadow.exe"
fi
if [[ -f "${SOURCE_ROOT}/host-integration.sha256" ]]; then
    install -m 0644 "${SOURCE_ROOT}/host-integration.sha256" "${INSTALL_ROOT}/"
fi

# The former KWin rule forced system borders and could leave WeCom windows at
# the topmost level. Remove obsolete helpers during in-place upgrades,
# including the retired shadow suppressor.
rm -f -- \
    "${INSTALL_ROOT}/scripts/install-kwin-rule.sh" \
    "${INSTALL_ROOT}/scripts/install-deepin-official-wecom.sh" \
    "${INSTALL_ROOT}/scripts/suppress-wecom-shadow.sh"
"${INSTALL_ROOT}/scripts/remove-stale-kwin-rule.sh"

install -m 644 "${SOURCE_ROOT}/README.md" "${INSTALL_ROOT}/README.md"
install -m 644 "${SOURCE_ROOT}/TODO.md" "${INSTALL_ROOT}/TODO.md"
install -m 644 "${SOURCE_ROOT}/PACKAGING.md" "${INSTALL_ROOT}/PACKAGING.md"
install -m 644 "${SOURCE_ROOT}/THIRD_PARTY.md" "${INSTALL_ROOT}/THIRD_PARTY.md"
install -m 644 "${SOURCE_ROOT}/VERSION" "${INSTALL_ROOT}/VERSION"
chmod +x "${INSTALL_ROOT}"/scripts/*.sh

for unit_file in "${SOURCE_ROOT}"/systemd/*; do
    install -m 644 "${unit_file}" "${SYSTEMD_USER_DIR}/$(basename "${unit_file}")"
done

WECOM_PROJECT_DIR="${INSTALL_ROOT}" \
    "${INSTALL_ROOT}/scripts/install-user-integration.sh"
if [[ "${WECOM_HOST_APP_ID:-}" == 'io.github.loveyu.WeComWine.Deepin' ]]; then
    : > "${INSTALL_ROOT}/.flatpak-observed"
fi
WECOM_INSTALL_ROOT="${INSTALL_ROOT}" python3 \
    "${INSTALL_ROOT}/scripts/host-integration-files.py" record "${SOURCE_ROOT}"
if [[ "${WECOM_SKIP_SYSTEMD_RELOAD:-0}" != "1" ]]; then
    systemctl --user daemon-reload
    # Direct Flatpak launches bypass the application target, so this helper
    # must also run independently in the current and future login sessions.
    systemctl --user enable --now wecom-flatpak-poc-window-integration.service \
        wecom-flatpak-poc-host-integration.service
    printf '已启用企业微信窗口、图标、剪贴板集成及卸载监视服务。\n'
fi

printf '用户级文件已安装到 %s\n' "${INSTALL_ROOT}"
printf '企业微信未自动启动。首次部署请执行：\n'
printf '  systemctl --user enable --now wecom-flatpak-poc.target\n'
