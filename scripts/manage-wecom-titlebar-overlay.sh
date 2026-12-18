#!/usr/bin/env bash

set -Eeuo pipefail

export LC_ALL=C

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
readonly ACTIVE_WINDOW_PROPERTY="_NET_ACTIVE_WINDOW"
readonly CLIENT_LIST_PROPERTY="_NET_CLIENT_LIST_STACKING"
event_pid=''
cleanup_started=0
wmctrl_available=0
shadow_cleanup_available=0
shadow_cleanup_pid=''
tooltip_cleanup_available=0
tooltip_cleanup_pid=''
last_active_window=''
last_non_wecom_active_window=''
last_scan_found_wecom=0
declare -A hidden_windows=()

log() {
    printf '%s titlebar-overlay-manager: %s\n' \
        "$(date '+%Y-%m-%dT%H:%M:%S.%3N%:z')" "$*"
}

window_properties() {
    local window_id="$1"

    LC_ALL=C.UTF-8 xprop -id "${window_id}" \
        WM_CLASS \
        _NET_WM_NAME \
        WM_HINTS \
        _NET_WM_WINDOW_TYPE \
        _NET_WM_STATE \
        WM_TRANSIENT_FOR 2>/dev/null
}

window_details() {
    local window_id="$1"

    xwininfo -id "${window_id}" 2>/dev/null | awk '
        /Absolute upper-left X:/ { x = $4 }
        /Absolute upper-left Y:/ { y = $4 }
        /^  Width:/ { width = $2 }
        /^  Height:/ { height = $2 }
        /^  Depth:/ { depth = $2 }
        /Map State:/ { map_state = $3 }
        /Override Redirect State:/ { override_redirect = $4 }
        END {
            if (x != "" && y != "" && width != "" && height != "" &&
                depth != "" && map_state != "" && override_redirect != "") {
                print x, y, width, height, depth, map_state, override_redirect
            } else {
                exit 1
            }
        }
    '
}

titlebar_owner() {
    local window_id="$1"
    local properties=''
    local owner_id=''
    local owner_properties=''
    local overlay_x overlay_y overlay_width overlay_height overlay_depth
    local overlay_map_state overlay_override_redirect
    local owner_x owner_y owner_width owner_height owner_depth
    local owner_map_state owner_override_redirect
    local dx dy dw

    properties="$(window_properties "${window_id}")" || return 1
    grep -Eqi '^WM_CLASS\(STRING\) = "wxwork\.exe", "(wxwork\.exe|Wine|com\.qq\.weixin\.work\.deepin)"$' \
        <<< "${properties}" || return 1
    grep -Eq '^_NET_WM_NAME\([^)]*\) = *$' \
        <<< "${properties}" || return 1
    grep -Eq '^_NET_WM_WINDOW_TYPE.*_NET_WM_WINDOW_TYPE_DIALOG' \
        <<< "${properties}" || return 1
    grep -Fq 'Client accepts input or input focus: False' \
        <<< "${properties}" || return 1

    owner_id="$(awk '/^WM_TRANSIENT_FOR/ { print $NF; exit }' \
        <<< "${properties}")"
    [[ "${owner_id}" =~ ^0x[0-9a-fA-F]+$ ]] || return 1

    owner_properties="$(window_properties "${owner_id}")" || return 1
    grep -Eqi '^WM_CLASS\(STRING\) = "wxwork\.exe", "(wxwork\.exe|Wine|com\.qq\.weixin\.work\.deepin)"$' \
        <<< "${owner_properties}" || return 1
    grep -Eq '^_NET_WM_WINDOW_TYPE.*_NET_WM_WINDOW_TYPE_NORMAL' \
        <<< "${owner_properties}" || return 1
    grep -Eq '^_NET_WM_STATE.*_NET_WM_STATE_MAXIMIZED_VERT' \
        <<< "${owner_properties}" || return 1
    grep -Eq '^_NET_WM_STATE.*_NET_WM_STATE_MAXIMIZED_HORZ' \
        <<< "${owner_properties}" || return 1

    read -r overlay_x overlay_y overlay_width overlay_height overlay_depth \
        overlay_map_state overlay_override_redirect \
        < <(window_details "${window_id}") || return 1
    read -r owner_x owner_y owner_width owner_height owner_depth \
        owner_map_state owner_override_redirect \
        < <(window_details "${owner_id}") || return 1

    [[ "${overlay_override_redirect}" == "yes" ]] || return 1
    [[ "${owner_override_redirect}" == "no" ]] || return 1
    (( overlay_depth == 32 && owner_depth == 24 )) || return 1
    (( overlay_height >= 24 && overlay_height <= 96 )) || return 1
    (( owner_height >= overlay_height * 4 )) || return 1
    dx=$(( overlay_x - owner_x )); (( dx < 0 )) && dx=$(( -dx ))
    dy=$(( overlay_y - owner_y )); (( dy < 0 )) && dy=$(( -dy ))
    dw=$(( overlay_width - owner_width )); (( dw < 0 )) && dw=$(( -dw ))
    (( dx <= 8 && dy <= 8 && dw <= 8 )) || return 1

    local owner_fullscreen=0
    if grep -Eq '^_NET_WM_STATE.*_NET_WM_STATE_FULLSCREEN' <<< "${owner_properties}"; then
        owner_fullscreen=1
    fi
    printf '%s %s %s\n' "${owner_id}" "${overlay_map_state}" "${owner_fullscreen}"
}

active_window() {
    local output=''
    output="$(xprop -root "${ACTIVE_WINDOW_PROPERTY}" 2>/dev/null || true)"
    awk 'match($0, /0x[0-9a-fA-F]+/) { print substr($0, RSTART, RLENGTH); exit }' <<< "${output}"
}

restore_maximized_work_area() {
    local owner_id="$1"
    local owner_fullscreen="${2:-0}"

    (( wmctrl_available != 0 && owner_fullscreen != 0 )) || return 0
    # The custom maximize button can leave both maximized and fullscreen
    # hints on the main window. Ask the WM to drop only fullscreen so the
    # maximized geometry is recalculated against the desktop work area.
    if wmctrl -ir "${owner_id}" -b remove,fullscreen >/dev/null 2>&1; then
        log "restored work-area owner=${owner_id} removed-state=fullscreen"
    fi
}

sync_window() {
    local window_id="$1"
    local current_active_window="$2"
    local owner_info=''
    local owner_id=''
    local map_state=''
    local owner_fullscreen=0

    owner_info="$(titlebar_owner "${window_id}")" || {
        unset 'hidden_windows['"${window_id}"']'
        return 0
    }
    read -r owner_id map_state owner_fullscreen <<< "${owner_info}"
    restore_maximized_work_area "${owner_id}" "${owner_fullscreen}"

    if [[ "${current_active_window,,}" == "${owner_id,,}" ]]; then
        if [[ -n "${hidden_windows[${window_id}]:-}" && \
              "${map_state}" != "IsViewable" ]]; then
            if xdotool windowmap "${window_id}" >/dev/null 2>&1; then
                unset 'hidden_windows['"${window_id}"']'
                log "restored window=${window_id} owner=${owner_id}"
            fi
        fi
    elif [[ "${map_state}" == "IsViewable" ]]; then
        if xdotool windowunmap "${window_id}" >/dev/null 2>&1; then
            hidden_windows["${window_id}"]="${owner_id}"
            log "hidden window=${window_id} inactive-owner=${owner_id}"
        fi
    fi
}

trigger_tooltip_cleanup() {
    (( tooltip_cleanup_available != 0 )) || return 0
    if [[ -n "${tooltip_cleanup_pid}" ]]; then
        if kill -0 "${tooltip_cleanup_pid}" 2>/dev/null; then
            return 0
        fi
        wait "${tooltip_cleanup_pid}" 2>/dev/null || true
    fi
    log 'tooltip-cleanup triggered on WeCom focus leave'
    timeout -k 3s 8s "${SCRIPT_DIR}/cleanup-wecom-stuck-tooltip.sh" &
    tooltip_cleanup_pid=$!
}

trigger_shadow_cleanup() {
    local current_active_window="$1"
    local properties=''
    local was_wecom_active=0

    [[ "${current_active_window}" != "${last_active_window}" ]] || return 0
    if [[ -n "${last_active_window}" ]]; then
        was_wecom_active=1
    fi
    # A new active window may publish its hints after the activation event.
    # Cache confirmed non-WeCom windows so idle scans do not re-query xprop.
    last_active_window=''
    if (( was_wecom_active != 0 )); then
        trigger_tooltip_cleanup
    fi
    (( shadow_cleanup_available != 0 )) || return 0
    [[ -n "${current_active_window}" && "${current_active_window}" != '0x0' ]] || {
        last_non_wecom_active_window="${current_active_window}"
        return 0
    }
    [[ "${current_active_window}" != "${last_non_wecom_active_window}" ]] || return 0
    properties="$(window_properties "${current_active_window}")" || return 0
    if ! grep -Eqi '^WM_CLASS\(STRING\) = "wxwork\.exe", "(wxwork\.exe|Wine|com\.qq\.weixin\.work\.deepin)"$' \
        <<< "${properties}" || \
       ! grep -Eq '^_NET_WM_NAME\([^)]*\) = "企业微信"$' \
        <<< "${properties}" || \
       ! grep -Eq '^_NET_WM_WINDOW_TYPE.*_NET_WM_WINDOW_TYPE_NORMAL' \
        <<< "${properties}"; then
        # 已有 WM_CLASS 的明确非企微窗口缓存跳过，避免每轮空载重复 fork xprop。
        if grep -Fq 'WM_CLASS(' <<< "${properties}"; then
            last_non_wecom_active_window="${current_active_window}"
        fi
        return 0
    fi
    last_non_wecom_active_window=''

    # Coalesce activations while the previous check is running. Keep the
    # titlebar event loop responsive while the Wine helper starts and checks.
    if [[ -n "${shadow_cleanup_pid}" ]]; then
        if kill -0 "${shadow_cleanup_pid}" 2>/dev/null; then
            return 0
        fi
        wait "${shadow_cleanup_pid}" 2>/dev/null || true
    fi
    last_active_window="${current_active_window}"
    log "shadow-cleanup triggered owner=${current_active_window}"
    timeout -k 5s 15s "${SCRIPT_DIR}/inspect-wecom-shadow.sh" --cleanup &
    shadow_cleanup_pid=$!
}

scan_windows() {
    local current_active_window=''
    local window_tree=''
    local window_id=''
    local cached_window_id=''
    local found_wecom=0
    local -A active_windows=()

    current_active_window="$(active_window)"
    window_tree="$(xwininfo -root -tree 2>/dev/null || true)"
    while IFS= read -r window_id; do
        [[ -n "${window_id}" ]] || continue
        found_wecom=1
        active_windows["${window_id}"]=1
        sync_window "${window_id}" "${current_active_window}"
    done < <(awk '
        tolower($0) ~ /\(has no name\): \("wxwork\.exe" "(wxwork\.exe|wine|com\.qq\.weixin\.work\.deepin)"\)/ {
            split($7, dimensions, "x")
            if (dimensions[1] + 0 > 400 && dimensions[2] + 0 >= 24 &&
                dimensions[2] + 0 <= 96) print $1
        }
    ' <<< "${window_tree}" | sort -u)

    for cached_window_id in "${!hidden_windows[@]}"; do
        if [[ -z "${active_windows[${cached_window_id}]:-}" ]]; then
            unset 'hidden_windows['"${cached_window_id}"']'
        fi
    done
    trigger_shadow_cleanup "${current_active_window}"
    if (( found_wecom != 0 )) || [[ -n "${last_active_window}" ]]; then
        last_scan_found_wecom=1
    else
        last_scan_found_wecom=0
    fi
}

stop_event_reader() {
    if [[ -n "${event_pid}" ]]; then
        kill "${event_pid}" 2>/dev/null || true
        wait "${event_pid}" 2>/dev/null || true
        event_pid=''
    fi
}

restore_hidden_windows() {
    local window_id=''

    for window_id in "${!hidden_windows[@]}"; do
        if titlebar_owner "${window_id}" >/dev/null 2>&1; then
            xdotool windowmap "${window_id}" >/dev/null 2>&1 || true
        fi
    done
    hidden_windows=()
}

cleanup() {
    if (( cleanup_started != 0 )); then
        return
    fi
    cleanup_started=1
    stop_event_reader
    if [[ -n "${shadow_cleanup_pid}" ]]; then
        kill "${shadow_cleanup_pid}" 2>/dev/null || true
        wait "${shadow_cleanup_pid}" 2>/dev/null || true
    fi
    if [[ -n "${tooltip_cleanup_pid}" ]]; then
        kill "${tooltip_cleanup_pid}" 2>/dev/null || true
        wait "${tooltip_cleanup_pid}" 2>/dev/null || true
    fi
    restore_hidden_windows
}

trap 'cleanup; exit 0' TERM INT
trap cleanup EXIT

if [[ "${WECOM_MANAGE_TITLEBAR_OVERLAY:-1}" == "0" ]]; then
    log 'disabled: WECOM_MANAGE_TITLEBAR_OVERLAY=0'
    exit 0
fi

for command_name in xdotool xprop xwininfo awk grep stdbuf sort; do
    if ! command -v "${command_name}" >/dev/null 2>&1; then
        log "disabled: missing command=${command_name}"
        exit 69
    fi
done
if command -v wmctrl >/dev/null 2>&1; then
    wmctrl_available=1
else
    log 'work-area correction disabled: missing command=wmctrl'
fi

if [[ -z "${DISPLAY:-}" ]] && command -v systemctl >/dev/null 2>&1; then
    env_dump="$(systemctl --user show-environment 2>/dev/null || true)"
    for variable in DISPLAY XAUTHORITY DBUS_SESSION_BUS_ADDRESS; do
        [[ -n "${!variable:-}" ]] && continue
        value="$(sed -n "s/^${variable}=//p" <<< "${env_dump}" | head -n 1 || true)"
        [[ -n "${value}" ]] && export "${variable}=${value}"
    done
fi

if [[ -z "${DISPLAY:-}" ]]; then
    log 'disabled: DISPLAY is not set'
    exit 69
fi

if [[ "${WECOM_CLEANUP_SHADOW:-1}" != '0' && \
      -x "${SCRIPT_DIR}/inspect-wecom-shadow.sh" ]]; then
    shadow_cleanup_available=1
    for command_name in flatpak timeout; do
        if ! command -v "${command_name}" >/dev/null 2>&1; then
            shadow_cleanup_available=0
            log "shadow-cleanup disabled: missing command=${command_name}"
            break
        fi
    done
    if [[ ! -f "${SCRIPT_DIR}/../bin/inspect-wecom-shadow.exe" ]] && \
       ! command -v i686-w64-mingw32-gcc >/dev/null 2>&1; then
        shadow_cleanup_available=0
        log 'shadow-cleanup disabled: missing packaged probe and compiler'
    fi
fi
if [[ "${WECOM_CLEANUP_STUCK_TOOLTIP:-1}" != '0' && \
      -x "${SCRIPT_DIR}/cleanup-wecom-stuck-tooltip.sh" ]] && \
   command -v timeout >/dev/null 2>&1 && \
   { command -v qdbus6 >/dev/null 2>&1 || command -v qdbus >/dev/null 2>&1; }; then
    tooltip_cleanup_available=1
fi

scan_windows
if [[ "${1:-}" == "--once" ]]; then
    if [[ -n "${shadow_cleanup_pid}" ]]; then
        wait "${shadow_cleanup_pid}" || true
        shadow_cleanup_pid=''
    fi
    exit 0
fi

while true; do
    coproc WECOM_XPROP_EVENTS {
        exec stdbuf -oL xprop -spy -root \
            "${ACTIVE_WINDOW_PROPERTY}" "${CLIENT_LIST_PROPERTY}" 2>/dev/null
    }
    event_pid="${WECOM_XPROP_EVENTS_PID:-}"
    event_fd="${WECOM_XPROP_EVENTS[0]:-}"
    if [[ -z "${event_pid}" || -z "${event_fd}" ]]; then
        wait "${event_pid}" 2>/dev/null || true
        event_pid=''
        sleep 1
        continue
    fi

    while true; do
        read_timeout=2
        (( last_scan_found_wecom == 0 )) && read_timeout=5
        if IFS= read -r -t "${read_timeout}" -u "${event_fd}" _event; then
            # 合并同一时刻涌入的根属性事件，避免切换焦点时积压延迟。
            while IFS= read -r -t 0 -u "${event_fd}" _discard; do
                IFS= read -r -t 0.01 -u "${event_fd}" _discard || break
            done
            scan_windows
            if (( last_scan_found_wecom != 0 )); then
                # Wine can map the unmanaged titlebar shortly after KWin has
                # published the managed owner in the client list.
                sleep 0.1
                scan_windows
                sleep 0.4
                scan_windows
            fi
        elif kill -0 "${event_pid}" 2>/dev/null; then
            # Catch delayed window creation and application-driven remaps.
            scan_windows
        else
            break
        fi
    done

    wait "${event_pid}" 2>/dev/null || true
    event_pid=''
    sleep 1
done
