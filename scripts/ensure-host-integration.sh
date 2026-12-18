#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
PROJECT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"

if [[ "${1:-}" != '--host' ]]; then
    app_path="$(awk -F= '$1 == "app-path" { print substr($0, index($0, "=") + 1); exit }' /.flatpak-info)"
    [[ "${app_path}" == /* ]] || exit 65
    exec flatpak-spawn --host bash \
        "${app_path}/share/wecom-host-integration/scripts/ensure-host-integration.sh" --host
fi

# 宿主环境由 flatpak-spawn --host 提供，不沿用沙箱的 XDG 数据目录。
INSTALL_ROOT="${WECOM_INSTALL_ROOT:-${XDG_DATA_HOME:-${HOME}/.local/share}/wecom-wine-flatpak}"
lock_dir="${XDG_RUNTIME_DIR:-${XDG_STATE_HOME:-${HOME}/.local/state}/wecom-flatpak-poc}"
mkdir -p -- "${lock_dir}"
exec 9> "${lock_dir}/wecom-host-integration-${UID}.lock"
flock 9

if ! cmp -s "${PROJECT_DIR}/host-integration.sha256" "${INSTALL_ROOT}/host-integration.sha256" || \
   ! (cd "${INSTALL_ROOT}" && sha256sum --check --quiet host-integration.sha256); then
    WECOM_HOST_LOCK_HELD=1 \
    WECOM_HOST_APP_ID=io.github.loveyu.WeComWine.Deepin \
        bash "${PROJECT_DIR}/scripts/install-user.sh"
else
    systemctl --user start wecom-flatpak-poc-window-integration.service \
        wecom-flatpak-poc-host-integration.service
fi
printf '企业微信宿主集成已就绪。\n'
