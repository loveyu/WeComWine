#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
source "${SCRIPT_DIR}/common.sh"
load_desktop_environment
icon_pid=''
clipboard_pid=''
helpers_active=0
observation_file="${SCRIPT_DIR}/../.flatpak-observed"

stop_helpers() {
    local helper_pid=''
    for helper_pid in "${icon_pid}" "${clipboard_pid}"; do
        [[ -n "${helper_pid}" ]] || continue
        kill "${helper_pid}" 2>/dev/null || true
        wait "${helper_pid}" 2>/dev/null || true
    done
    icon_pid=''
    clipboard_pid=''
    helpers_active=0
}
trap stop_helpers EXIT
trap 'exit 0' TERM INT

ensure_helpers_running() {
    if [[ "${WECOM_MANAGE_WINDOW_ICON:-1}" != '0' ]]; then
        if [[ -z "${icon_pid}" ]] || ! kill -0 "${icon_pid}" 2>/dev/null; then
            [[ -n "${icon_pid}" ]] && wait "${icon_pid}" 2>/dev/null || true
            "${SCRIPT_DIR}/manage-wecom-window-icon.sh" &
            icon_pid=$!
        fi
    fi
    if [[ "${WECOM_IMAGE_CLIPBOARD_BRIDGE:-1}" != '0' ]]; then
        if [[ -z "${clipboard_pid}" ]] || ! kill -0 "${clipboard_pid}" 2>/dev/null; then
            [[ -n "${clipboard_pid}" ]] && wait "${clipboard_pid}" 2>/dev/null || true
            "${SCRIPT_DIR}/bridge-wecom-image-clipboard.sh" &
            clipboard_pid=$!
        fi
    fi
    helpers_active=1
}

while true; do
    # list/ps 都是本机查询。查询失败时保留文件，等待下一次检查。
    if applications="$(flatpak list --app --columns=application)"; then
        if grep -Eq '^io\.github\.loveyu\.WeComWine(\.Deepin)?$' <<< "${applications}"; then
            [[ -f "${observation_file}" ]] || : > "${observation_file}"
        elif [[ -f "${observation_file}" ]]; then
            stop_helpers
            printf '企业微信 Flatpak 已卸载，开始清理本项目宿主集成。\n'
            exec env WECOM_UNINSTALL_FROM_SERVICE=1 "${SCRIPT_DIR}/uninstall-user.sh"
        fi
    fi
    if instances="$(flatpak ps --columns=instance,application)"; then
        active_instances="$(awk '$2 == "io.github.loveyu.WeComWine.Deepin" { print $1 }' <<< "${instances}" | sort)"
        if [[ -n "${active_instances}" ]]; then
            ensure_helpers_running
        elif (( helpers_active != 0 )); then
            stop_helpers
        fi
    fi
    sleep 5
done
