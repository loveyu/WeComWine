#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
source "${SCRIPT_DIR}/common.sh"
load_desktop_environment
icon_pid=''
clipboard_pid=''
tray_pid=''
icon_disabled=0
clipboard_disabled=0
tray_disabled=0
helpers_active=0
active_instance_id=''
list_check_counter=0
ps_check_counter=0
observation_file="${SCRIPT_DIR}/../.flatpak-observed"

run_flatpak() {
    if command -v timeout >/dev/null 2>&1; then
        timeout 5s flatpak "$@"
    else
        flatpak "$@"
    fi
}

stop_helpers() {
    local helper_pid=''
    for helper_pid in "${icon_pid}" "${clipboard_pid}" "${tray_pid}"; do
        [[ -n "${helper_pid}" ]] || continue
        kill "${helper_pid}" 2>/dev/null || true
        wait "${helper_pid}" 2>/dev/null || true
    done
    icon_pid=''
    clipboard_pid=''
    tray_pid=''
    icon_disabled=0
    clipboard_disabled=0
    tray_disabled=0
    helpers_active=0
    active_instance_id=''
    ps_check_counter=0
}
trap stop_helpers EXIT
trap 'exit 0' TERM INT

ensure_helpers_running() {
    local helper_exit=0

    if [[ "${WECOM_MANAGE_WINDOW_ICON:-1}" != '0' ]] && (( icon_disabled == 0 )); then
        if [[ -n "${icon_pid}" ]] && ! kill -0 "${icon_pid}" 2>/dev/null; then
            helper_exit=0
            wait "${icon_pid}" 2>/dev/null || helper_exit=$?
            icon_pid=''
            # 正常降级退出（缺依赖 69 或被抢锁退出 0）时，本轮实例周期不再反复拉起。
            if (( helper_exit == 0 || helper_exit == 69 )); then
                icon_disabled=1
            fi
        fi
        if [[ -z "${icon_pid}" ]] && (( icon_disabled == 0 )); then
            "${SCRIPT_DIR}/manage-wecom-window-icon.sh" &
            icon_pid=$!
        fi
    fi
    if [[ "${WECOM_IMAGE_CLIPBOARD_BRIDGE:-1}" != '0' ]] && (( clipboard_disabled == 0 )); then
        if [[ -n "${clipboard_pid}" ]] && ! kill -0 "${clipboard_pid}" 2>/dev/null; then
            helper_exit=0
            wait "${clipboard_pid}" 2>/dev/null || helper_exit=$?
            clipboard_pid=''
            if (( helper_exit == 0 || helper_exit == 69 )); then
                clipboard_disabled=1
            fi
        fi
        if [[ -z "${clipboard_pid}" ]] && (( clipboard_disabled == 0 )); then
            "${SCRIPT_DIR}/bridge-wecom-image-clipboard.sh" &
            clipboard_pid=$!
        fi
    fi
    if [[ "${WECOM_PARK_TRAY_CONTAINER:-1}" != '0' ]] && (( tray_disabled == 0 )); then
        if [[ -n "${tray_pid}" ]] && ! kill -0 "${tray_pid}" 2>/dev/null; then
            helper_exit=0
            wait "${tray_pid}" 2>/dev/null || helper_exit=$?
            tray_pid=''
            if (( helper_exit == 0 || helper_exit == 69 )); then
                tray_disabled=1
            fi
        fi
        if [[ -z "${tray_pid}" ]] && (( tray_disabled == 0 )); then
            "${SCRIPT_DIR}/park-wecom-tray-container.sh" &
            tray_pid=$!
        fi
    fi
    helpers_active=1
}

while true; do
    # 卸载检查每 30 秒执行一次（首次立即执行），降低常驻空闲的 flatpak fork 频率。
    if (( list_check_counter == 0 )); then
        if applications="$(run_flatpak list --app --columns=application)"; then
            if grep -Eq '^io\.github\.loveyu\.WeComWine(\.Deepin)?$' <<< "${applications}"; then
                [[ -f "${observation_file}" ]] || : > "${observation_file}"
            elif [[ -f "${observation_file}" ]]; then
                stop_helpers
                printf '企业微信 Flatpak 已卸载，开始清理本项目宿主集成。\n'
                exec env WECOM_UNINSTALL_FROM_SERVICE=1 "${SCRIPT_DIR}/uninstall-user.sh"
            fi
        fi
    fi
    list_check_counter=$(( (list_check_counter + 1) % 6 ))

    # 实例存活期间优先通过 $XDG_RUNTIME_DIR/.flatpak/<instance> 零 fork 判活，
    # 仅在目录消失、尚未记录实例或每 30 秒兜底复核时调用 flatpak ps。
    if (( helpers_active != 0 && ps_check_counter != 0 )) && \
       [[ -n "${active_instance_id}" && -n "${XDG_RUNTIME_DIR:-}" && \
          -d "${XDG_RUNTIME_DIR}/.flatpak/${active_instance_id}" ]]; then
        ensure_helpers_running
    elif instances="$(run_flatpak ps --columns=instance,application)"; then
        active_instances="$(awk '$2 == "io.github.loveyu.WeComWine.Deepin" { print $1; exit }' <<< "${instances}")"
        if [[ -n "${active_instances}" ]]; then
            active_instance_id="${active_instances}"
            ensure_helpers_running
        elif (( helpers_active != 0 )); then
            stop_helpers
        fi
    fi
    ps_check_counter=$(( (ps_check_counter + 1) % 6 ))
    sleep 5
done
