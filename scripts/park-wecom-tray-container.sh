#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
source "${SCRIPT_DIR}/common.sh"

load_desktop_environment
exec 8> "${XDG_RUNTIME_DIR:-${STATE_DIR}}/wecom-tray-container.lock"
flock -n 8 || exit 0

if [[ "${XDG_SESSION_TYPE:-}" != "wayland" && -z "${WAYLAND_DISPLAY:-}" ]]; then
    exit 0
fi

if ! command -v python3 >/dev/null 2>&1; then
    printf '企业微信托盘容器归位助手已禁用：宿主缺少 python3\n' >&2
    exit 69
fi

exec python3 "${SCRIPT_DIR}/park-wecom-tray-container.py" "$@"
