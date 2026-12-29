#!/usr/bin/env bash

set -Eeuo pipefail

export LC_ALL=C

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
readonly ACTIVE_WINDOW_PROPERTY="_NET_ACTIVE_WINDOW"
readonly CLIENT_LIST_PROPERTY="_NET_CLIENT_LIST_STACKING"
readonly ORPHAN_SHADOW_COOLDOWN_SECONDS="${WECOM_ORPHAN_SHADOW_COOLDOWN_SECONDS:-30}"
event_pid=''
cleanup_started=0
wmctrl_available=0
shadow_cleanup_available=0
shadow_cleanup_pid=''
tooltip_cleanup_available=0
tooltip_cleanup_pid=''
last_active_window=''
last_wecom_subwindow=''
last_wecom_active=0
last_wecom_active_normal=0
last_non_wecom_active_window=''
last_raised_active_window=''
last_checked_stacking=''
last_scan_found_wecom=0
declare -A hidden_windows=()
declare -A checked_orphan_shadows=()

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

root_window_state() {
    local output=''

    output="$(xprop -root "${ACTIVE_WINDOW_PROPERTY}" "${CLIENT_LIST_PROPERTY}" 2>/dev/null || true)"
    awk '
        /^_NET_ACTIVE_WINDOW\(/ {
            if (match($0, /0x[0-9a-fA-F]+/)) {
                print "A", substr($0, RSTART, RLENGTH)
            }
            next
        }
        /^_NET_CLIENT_LIST_STACKING\(/ {
            line = $0
            while (match(line, /0x[0-9a-fA-F]+/)) {
                print "C", tolower(substr(line, RSTART, RLENGTH))
                line = substr(line, RSTART + RLENGTH)
            }
        }
    ' <<< "${output}"
}

is_window_viewable() {
    local window_id="$1"
    local details=''

    details="$(xwininfo -id "${window_id}" 2>/dev/null)" || return 1
    [[ "${details}" == *"Map State: IsViewable"* ]]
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
    local cached_owner="${hidden_windows[${window_id}]:-}"
    local owner_info=''
    local owner_id=''
    local map_state=''
    local owner_fullscreen=0

    # 未映射的顶栏在无需恢复（未在 hidden_windows 或主窗口不在前台）时直接短路，
    # 避免空闲态与服务重启后每轮重复执行十余次属性探测 fork。
    if [[ -z "${cached_owner}" || \
          "${current_active_window,,}" != "${cached_owner,,}" ]]; then
        if ! is_window_viewable "${window_id}"; then
            return 0
        fi
    fi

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

run_shadow_cleanup() {
    local reason="$1"

    (( shadow_cleanup_available != 0 )) || return 1
    if (( shadow_cleanup_triggered_this_scan != 0 )); then
        return 1
    fi
    # 合并短时间内的多次触发，避免同时拉起多个 Wine 查询进程阻塞主循环。
    if [[ -n "${shadow_cleanup_pid}" ]]; then
        if kill -0 "${shadow_cleanup_pid}" 2>/dev/null; then
            return 1
        fi
        wait "${shadow_cleanup_pid}" 2>/dev/null || true
    fi
    log "shadow-cleanup triggered ${reason}"
    timeout -k 5s 15s "${SCRIPT_DIR}/inspect-wecom-shadow.sh" --cleanup &
    shadow_cleanup_pid=$!
    shadow_cleanup_triggered_this_scan=1
    return 0
}

trigger_shadow_cleanup() {
    local current_active_window="$1"
    local has_managed_shadow_candidate="${2:-0}"
    local properties=''

    if [[ -n "${last_active_window}" && "${current_active_window}" == "${last_active_window}" ]]; then
        return 0
    fi
    if [[ -n "${last_wecom_subwindow}" && "${current_active_window}" == "${last_wecom_subwindow}" ]]; then
        return 0
    fi
    if (( last_wecom_active == 0 )) && [[ "${current_active_window}" == "${last_non_wecom_active_window}" ]]; then
        return 0
    fi

    if [[ -z "${current_active_window}" || "${current_active_window}" == '0x0' ]]; then
        last_active_window=''
        last_wecom_subwindow=''
        last_wecom_active_normal=0
        last_raised_active_window=''
        last_non_wecom_active_window="${current_active_window}"
        if (( last_wecom_active != 0 )); then
            last_wecom_active=0
            trigger_tooltip_cleanup
            if (( has_managed_shadow_candidate != 0 )); then
                run_shadow_cleanup 'reason=focus-leave' || true
            fi
        fi
        return 0
    fi

    properties="$(window_properties "${current_active_window}")" || return 0
    if ! grep -Eqi '^WM_CLASS\(STRING\) = "wxwork\.exe", "(wxwork\.exe|Wine|com\.qq\.weixin\.work\.deepin)"$' \
        <<< "${properties}"; then
        last_active_window=''
        last_wecom_subwindow=''
        last_wecom_active_normal=0
        last_raised_active_window=''
        # 已有 WM_CLASS 的明确非企微窗口缓存跳过，避免每轮空载重复 fork xprop。
        if grep -Fq 'WM_CLASS(' <<< "${properties}"; then
            last_non_wecom_active_window="${current_active_window}"
        else
            last_non_wecom_active_window=''
        fi
        if (( last_wecom_active != 0 )); then
            last_wecom_active=0
            trigger_tooltip_cleanup
            if (( has_managed_shadow_candidate != 0 )); then
                run_shadow_cleanup 'reason=focus-leave' || true
            fi
        fi
        return 0
    fi

    last_non_wecom_active_window=''
    last_wecom_active=1
    last_raised_active_window=''
    if grep -Eq '^_NET_WM_WINDOW_TYPE.*_NET_WM_WINDOW_TYPE_NORMAL' <<< "${properties}"; then
        last_wecom_active_normal=1
    else
        last_wecom_active_normal=0
    fi
    if (( last_wecom_active_normal != 0 )) && \
       grep -Eq '^_NET_WM_NAME\([^)]*\) = "企业微信"$' <<< "${properties}"; then
        last_wecom_subwindow=''
        last_active_window="${current_active_window}"
        # 仅当客户端列表中存在托管无标题企微窗口时才拉起 Wine 探针，避免切窗/关窗空跑抢占 wineserver。
        if (( has_managed_shadow_candidate != 0 )); then
            run_shadow_cleanup "owner=${current_active_window}" || true
        fi
    else
        # 仍在企业微信进程的子窗口（如预览/全局搜索/独立聊天窗）内，不误判为离开企业微信。
        last_active_window=''
        last_wecom_subwindow="${current_active_window}"
    fi
}

raise_occluded_wecom_active_window() {
    local current_active_window="$1"
    shift
    local active_key="${current_active_window,,}"
    local stacking_signature="${active_key}:$*"
    local seen_active=0
    local window_id=''
    local properties=''

    # 仅针对已获焦点的企微子窗口（非主窗口）：新弹窗刚映射时主窗口会短暂仍为活动窗口，
    # 绝不能把主窗口反手 raise 到刚弹出的预览窗上方；只当子窗口拿到焦点却仍被主窗遮挡时抬升。
    [[ -n "${last_wecom_subwindow}" ]] && (( last_wecom_active_normal != 0 )) || {
        last_checked_stacking=''
        return 0
    }
    [[ -n "${active_key}" && "${active_key}" != '0x0' ]] || return 0
    if [[ "${stacking_signature}" == "${last_checked_stacking}" || \
          "${last_raised_active_window}" == "${active_key}" ]]; then
        return 0
    fi
    last_checked_stacking="${stacking_signature}"

    # Wine 预览/子窗通过 XSetInputFocus 接管焦点时，KWin 不会自动 raiseWindow；
    # 若该已获焦点的企微 NORMAL 窗口仍被另一个企微 NORMAL 窗口（如最大化主窗）遮挡，
    # 立即执行一次 X11 windowraise 将其连同 transient 阴影一起抬回前台。
    for window_id in "$@"; do
        if (( seen_active == 0 )); then
            [[ "${window_id}" == "${active_key}" ]] && seen_active=1
            continue
        fi
        properties="$(window_properties "${window_id}")" || continue
        if grep -Eqi '^WM_CLASS\(STRING\) = "wxwork\.exe", "(wxwork\.exe|Wine|com\.qq\.weixin\.work\.deepin)"$' \
            <<< "${properties}" && \
           grep -Eq '^_NET_WM_WINDOW_TYPE.*_NET_WM_WINDOW_TYPE_NORMAL' \
            <<< "${properties}"; then
            if xdotool windowraise "${current_active_window}" >/dev/null 2>&1; then
                last_raised_active_window="${active_key}"
                log "raised occluded active WeCom window=${current_active_window} above=${window_id}"
            fi
            return 0
        fi
    done
}

check_orphan_shadow() {
    local window_id="$1"
    local window_key="${window_id,,}"
    local properties=''
    local owner_id=''
    local last_checked=''

    (( shadow_cleanup_available != 0 )) || return 0
    properties="$(window_properties "${window_id}")" || return 0
    grep -Eqi '^WM_CLASS\(STRING\) = "wxwork\.exe", "(wxwork\.exe|Wine|com\.qq\.weixin\.work\.deepin)"$' \
        <<< "${properties}" || return 0
    grep -Eq '^_NET_WM_NAME\([^)]*\) = *$' \
        <<< "${properties}" || return 0
    grep -Eq '^_NET_WM_WINDOW_TYPE.*_NET_WM_WINDOW_TYPE_DIALOG' \
        <<< "${properties}" || return 0
    grep -Fq 'Client accepts input or input focus: False' \
        <<< "${properties}" || return 0

    owner_id="$(awk '/^WM_TRANSIENT_FOR/ { print $NF; exit }' \
        <<< "${properties}")"
    [[ "${owner_id}" =~ ^0x[0-9a-fA-F]+$ ]] || return 0

    if is_window_viewable "${owner_id}"; then
        unset 'checked_orphan_shadows['"${window_key}"']'
        return 0
    fi

    last_checked="${checked_orphan_shadows[${window_key}]:-}"
    if [[ -n "${last_checked}" ]] && \
       (( SECONDS - last_checked < ORPHAN_SHADOW_COOLDOWN_SECONDS )); then
        return 0
    fi

    # 仅在实际启动新清理进程后记为已检，避免被旧清理进程合并跳过而漏清；
    # 超过冷却时间允许重检，覆盖 owner-hidden -> owner-invalid 过渡态或瞬时失败。
    if run_shadow_cleanup "orphan-shadow=${window_id} owner=${owner_id}"; then
        checked_orphan_shadows["${window_key}"]="${SECONDS}"
    fi
}

scan_windows() {
    local current_active_window=''
    local window_tree=''
    local kind=''
    local window_id=''
    local window_key=''
    local cached_window_id=''
    local found_wecom=0
    local shadow_cleanup_triggered_this_scan=0
    local -A active_windows=()
    local -A managed_clients=()
    local -a managed_client_order=()
    local -a orphan_candidates=()

    while IFS=' ' read -r kind window_id; do
        case "${kind}" in
            A) current_active_window="${window_id}" ;;
            C)
                if [[ -n "${window_id}" ]]; then
                    managed_clients["${window_id}"]=1
                    managed_client_order+=("${window_id}")
                fi
                ;;
        esac
    done < <(root_window_state)

    for window_key in "${!checked_orphan_shadows[@]}"; do
        if [[ -z "${managed_clients[${window_key}]:-}" ]]; then
            unset 'checked_orphan_shadows['"${window_key}"']'
        fi
    done

    window_tree="$(xwininfo -root -tree 2>/dev/null || true)"
    while IFS=' ' read -r kind window_id; do
        [[ -n "${window_id}" ]] || continue
        if [[ "${kind}" == 'T' ]]; then
            found_wecom=1
            active_windows["${window_id}"]=1
            sync_window "${window_id}" "${current_active_window}"
        elif [[ "${kind}" == 'U' ]]; then
            window_key="${window_id,,}"
            if [[ -n "${managed_clients[${window_key}]:-}" ]]; then
                found_wecom=1
                orphan_candidates+=("${window_id}")
            fi
        fi
    done < <(awk '
        tolower($0) ~ /\(has no name\): \("wxwork\.exe" "(wxwork\.exe|wine|com\.qq\.weixin\.work\.deepin)"\)/ {
            id = $1
            if (!seen_u[id]++) print "U", id
            split($7, dimensions, "x")
            if (dimensions[1] + 0 > 400 && dimensions[2] + 0 >= 24 &&
                dimensions[2] + 0 <= 96 && !seen_t[id]++) {
                print "T", id
            }
        }
    ' <<< "${window_tree}")

    for cached_window_id in "${!hidden_windows[@]}"; do
        if [[ -z "${active_windows[${cached_window_id}]:-}" ]]; then
            unset 'hidden_windows['"${cached_window_id}"']'
        fi
    done
    local has_managed_shadow_candidate=0
    (( ${#orphan_candidates[@]} > 0 )) && has_managed_shadow_candidate=1
    trigger_shadow_cleanup "${current_active_window}" "${has_managed_shadow_candidate}"
    raise_occluded_wecom_active_window "${current_active_window}" "${managed_client_order[@]}"
    for window_id in "${orphan_candidates[@]}"; do
        check_orphan_shadow "${window_id}"
    done
    if (( found_wecom != 0 )) || (( last_wecom_active != 0 )); then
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
   command -v timeout >/dev/null 2>&1; then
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
                # 用可被新事件立即打断的定时读替代死等 sleep，兼顾延迟映射顶栏与低延迟切窗响应。
                for followup_delay in 0.1 0.4; do
                    if IFS= read -r -t "${followup_delay}" -u "${event_fd}" _discard; then
                        while IFS= read -r -t 0 -u "${event_fd}" _discard; do
                            IFS= read -r -t 0.01 -u "${event_fd}" _discard || break
                        done
                    fi
                    scan_windows
                done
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
