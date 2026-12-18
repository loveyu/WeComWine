#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
# systemd 后续启动时不会继承安装命令的临时变量，已安装脚本从自身位置确定目录。
if [[ -z "${WECOM_INSTALL_ROOT:-}" && -f "${SCRIPT_DIR}/../.installed-files.json" ]]; then
    export WECOM_INSTALL_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"
fi
lock_dir="${XDG_RUNTIME_DIR:-${XDG_STATE_HOME:-${HOME}/.local/state}/wecom-flatpak-poc}"
mkdir -p -- "${lock_dir}"
exec 9> "${lock_dir}/wecom-host-integration-${UID}.lock"
flock 9
if [[ "${WECOM_UNINSTALL_FROM_SERVICE:-0}" == '1' ]]; then
    applications="$(flatpak list --app --columns=application)"
    if grep -Eq '^io\.github\.loveyu\.WeComWine(\.Deepin)?$' <<< "${applications}"; then
        printf '检测到企业微信已重新安装，保留宿主集成。\n'
        exec 9>&-
        exec "${SCRIPT_DIR}/manage-wecom-host-integration.sh"
    fi
fi
if [[ -x "${SCRIPT_DIR}/manage-wecom-kwin-focus-rule.sh" ]]; then
    "${SCRIPT_DIR}/manage-wecom-kwin-focus-rule.sh" --remove || true
fi
exec python3 "${SCRIPT_DIR}/host-integration-files.py" remove
