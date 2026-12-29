#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
SOURCE_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"
fixture_root="$(mktemp -d)"
mock_bin="${fixture_root}/bin"
call_log="${fixture_root}/calls.log"
manager_pid=''

cleanup() {
    if [[ -n "${manager_pid}" ]]; then
        kill "${manager_pid}" 2>/dev/null || true
        wait "${manager_pid}" 2>/dev/null || true
    fi
    rm -rf -- "${fixture_root}"
}
trap cleanup EXIT

mkdir -p "${mock_bin}"
cat > "${mock_bin}/mock-command" <<'EOF'
#!/usr/bin/env bash

set -Eeuo pipefail

command_name="$(basename "$0")"
case "${command_name}" in
    xwininfo)
        if [[ "${1:-}" == "-root" ]]; then
            printf '%s\n' \
                '     0x2000002 (has no name): ("wxwork.exe" "wxwork.exe")  1921x42+0+0  +0+0'
            if [[ -n "${MOCK_SHADOW_TREE_FILE:-}" && -s "${MOCK_SHADOW_TREE_FILE}" ]]; then
                cat "${MOCK_SHADOW_TREE_FILE}"
            fi
        elif [[ "${2:-}" == "0x2000002" ]]; then
            overlay_map_state='IsViewable'
            if [[ -n "${MOCK_OVERLAY_STATE_FILE:-}" && -f "${MOCK_OVERLAY_STATE_FILE}" ]]; then
                overlay_map_state="$(cat "${MOCK_OVERLAY_STATE_FILE}")"
            fi
            cat <<DETAILS
  Absolute upper-left X:  0
  Absolute upper-left Y:  0
  Width: 1921
  Height: 42
  Depth: 32
  Map State: ${overlay_map_state}
  Override Redirect State: yes
DETAILS
        elif [[ "${2:-}" == "0x2000001" ]]; then
            cat <<'DETAILS'
  Absolute upper-left X:  0
  Absolute upper-left Y:  0
  Width: 1920
  Height: 1080
  Depth: 24
  Map State: IsViewable
  Override Redirect State: no
DETAILS
        elif [[ "${2:-}" == "0x2000004" ]]; then
            owner_map_state='IsUnMapped'
            if [[ -n "${MOCK_SHADOW_OWNER_STATE_FILE:-}" && -f "${MOCK_SHADOW_OWNER_STATE_FILE}" ]]; then
                owner_map_state="$(cat "${MOCK_SHADOW_OWNER_STATE_FILE}")"
            fi
            cat <<DETAILS
  Absolute upper-left X:  100
  Absolute upper-left Y:  100
  Width: 240
  Height: 414
  Depth: 24
  Map State: ${owner_map_state}
  Override Redirect State: yes
DETAILS
        else
            exit 1
        fi
        ;;
    xprop)
        if [[ "${1:-}" == "-spy" ]]; then
            exec cat "${MOCK_EVENT_FIFO}"
        elif [[ "${1:-}" == "-root" ]]; then
            shift
            for prop_name in "$@"; do
                if [[ "${prop_name}" == "_NET_ACTIVE_WINDOW" ]]; then
                    if [[ -n "${MOCK_ACTIVE_FILE:-}" ]]; then
                        active_window="$(cat "${MOCK_ACTIVE_FILE}")"
                    else
                        active_window="${MOCK_ACTIVE_WINDOW:-0x2000001}"
                    fi
                    printf '_NET_ACTIVE_WINDOW(WINDOW): window id # %s\n' "${active_window}"
                elif [[ "${prop_name}" == "_NET_CLIENT_LIST_STACKING" ]]; then
                    if [[ -n "${MOCK_CLIENT_LIST_FILE:-}" && -f "${MOCK_CLIENT_LIST_FILE}" ]]; then
                        client_list="$(cat "${MOCK_CLIENT_LIST_FILE}")"
                    else
                        client_list="${MOCK_CLIENT_LIST:-0x2000001}"
                    fi
                    printf '_NET_CLIENT_LIST_STACKING(WINDOW): window id # %s\n' "${client_list}"
                fi
            done
        elif [[ "${2:-}" == "0x2000002" ]]; then
            cat <<'PROPERTIES'
WM_CLASS(STRING) = "wxwork.exe", "wxwork.exe"
_NET_WM_NAME(UTF8_STRING) =
WM_HINTS(WM_HINTS):
        Client accepts input or input focus: False
_NET_WM_WINDOW_TYPE(ATOM) = _NET_WM_WINDOW_TYPE_DIALOG
_NET_WM_STATE:  not found.
WM_TRANSIENT_FOR(WINDOW): window id # 0x2000001
PROPERTIES
        elif [[ "${2:-}" == "0x2000003" ]]; then
            cat <<'PROPERTIES'
WM_CLASS(STRING) = "wxwork.exe", "com.qq.weixin.work.deepin"
_NET_WM_NAME(UTF8_STRING) =
WM_HINTS(WM_HINTS):
        Client accepts input or input focus: False
_NET_WM_WINDOW_TYPE(ATOM) = _NET_WM_WINDOW_TYPE_DIALOG
_NET_WM_STATE:  not found.
WM_TRANSIENT_FOR(WINDOW): window id # 0x2000004
PROPERTIES
        elif [[ "${2:-}" == "0x2000005" ]]; then
            cat <<'PROPERTIES'
WM_CLASS(STRING) = "wxwork.exe", "com.qq.weixin.work.deepin"
_NET_WM_NAME(UTF8_STRING) = "预览"
_NET_WM_WINDOW_TYPE(ATOM) = _NET_WM_WINDOW_TYPE_NORMAL
_NET_WM_STATE(ATOM) =
WM_TRANSIENT_FOR:  not found.
PROPERTIES
        elif [[ "${2:-}" == "0x2000001" ]]; then
            printf 'WM_CLASS(STRING) = "%s", "%s"\n' \
                "${MOCK_MAIN_CLASS:-wxwork.exe}" "${MOCK_MAIN_CLASS:-wxwork.exe}"
            printf '_NET_WM_NAME(UTF8_STRING) = "企业微信"\n'
            printf '_NET_WM_WINDOW_TYPE(ATOM) = %s\n' \
                "${MOCK_WINDOW_TYPE:-_NET_WM_WINDOW_TYPE_NORMAL}"
            if [[ "${MOCK_FULLSCREEN:-1}" == "1" ]]; then
                printf '%s\n' '_NET_WM_STATE(ATOM) = _NET_WM_STATE_MAXIMIZED_VERT, _NET_WM_STATE_MAXIMIZED_HORZ, _NET_WM_STATE_FULLSCREEN'
            else
                printf '%s\n' '_NET_WM_STATE(ATOM) = _NET_WM_STATE_MAXIMIZED_VERT, _NET_WM_STATE_MAXIMIZED_HORZ'
            fi
            printf '%s\n' 'WM_TRANSIENT_FOR:  not found.'
        else
            exit 1
        fi
        ;;
    wmctrl|xdotool)
        printf '%s %s\n' "${command_name}" "$*" >> "${MOCK_CALL_LOG}"
        if [[ "${command_name}" == "xdotool" && -n "${MOCK_OVERLAY_STATE_FILE:-}" ]]; then
            if [[ "${1:-}" == "windowunmap" && "${2:-}" == "0x2000002" ]]; then
                printf 'IsUnMapped\n' > "${MOCK_OVERLAY_STATE_FILE}"
            elif [[ "${1:-}" == "windowmap" && "${2:-}" == "0x2000002" ]]; then
                printf 'IsViewable\n' > "${MOCK_OVERLAY_STATE_FILE}"
            fi
        fi
        ;;
    *)
        exit 127
        ;;
esac
EOF
chmod +x "${mock_bin}/mock-command"
for command_name in wmctrl xdotool xprop xwininfo flatpak i686-w64-mingw32-gcc; do
    ln -s mock-command "${mock_bin}/${command_name}"
done

MOCK_CALL_LOG="${call_log}" \
WECOM_CLEANUP_SHADOW=0 \
PATH="${mock_bin}:${PATH}" \
    bash "${SOURCE_ROOT}/scripts/manage-wecom-titlebar-overlay.sh" --once \
    > "${fixture_root}/fullscreen.log"

grep -Fxq -- 'wmctrl -ir 0x2000001 -b remove,fullscreen' "${call_log}"
grep -Fq 'restored work-area owner=0x2000001 removed-state=fullscreen' \
    "${fixture_root}/fullscreen.log"
if grep -Fq 'xdotool ' "${call_log}"; then
    printf '活动主窗口不应触发顶栏映射变更。\n' >&2
    exit 1
fi

printf '' > "${call_log}"
MOCK_CALL_LOG="${call_log}" \
MOCK_FULLSCREEN=0 \
WECOM_CLEANUP_SHADOW=0 \
PATH="${mock_bin}:${PATH}" \
    bash "${SOURCE_ROOT}/scripts/manage-wecom-titlebar-overlay.sh" --once \
    > "${fixture_root}/maximized.log"

if [[ -s "${call_log}" ]]; then
    printf '未进入全屏的最大化窗口不应触发窗口状态变更。\n' >&2
    exit 1
fi

printf '企业微信最大化工作区修正测试通过。\n'

# Exercise the activation hook with a stand-in cleanup command. The tests
# must never query or close windows in the real desktop session.
manager_dir="${fixture_root}/manager"
cleanup_log="${fixture_root}/cleanup.log"
tooltip_log="${fixture_root}/tooltip.log"
mkdir -p "${manager_dir}"
cp "${SOURCE_ROOT}/scripts/manage-wecom-titlebar-overlay.sh" "${manager_dir}/"
cat > "${manager_dir}/inspect-wecom-shadow.sh" <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail
if [[ -n "${MOCK_CLEANUP_DELAY_FILE:-}" && -s "${MOCK_CLEANUP_DELAY_FILE}" ]]; then
    sleep "$(cat "${MOCK_CLEANUP_DELAY_FILE}")"
fi
printf '%s\n' "$*" >> "${MOCK_CLEANUP_LOG}"
EOF
chmod +x "${manager_dir}/inspect-wecom-shadow.sh"
cat > "${manager_dir}/cleanup-wecom-stuck-tooltip.sh" <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail
printf 'tooltip-cleanup\n' >> "${MOCK_TOOLTIP_LOG}"
EOF
chmod +x "${manager_dir}/cleanup-wecom-stuck-tooltip.sh"

run_activation_check() {
    MOCK_CALL_LOG="${call_log}" \
    MOCK_CLEANUP_LOG="${cleanup_log}" \
    MOCK_FULLSCREEN=0 \
    WECOM_CLEANUP_SHADOW=1 \
    PATH="${mock_bin}:${PATH}" \
        bash "${manager_dir}/manage-wecom-titlebar-overlay.sh" --once \
        > "${fixture_root}/activation.log"
}

# Without any managed untitled shadow window in _NET_CLIENT_LIST_STACKING,
# main-window activation skips launching the Wine probe to avoid idle stalls.
run_activation_check
[[ ! -e "${cleanup_log}" ]]

# When a managed untitled shadow candidate is present, main-window activation
# triggers cleanup; non-WeCom or non-NORMAL active windows still do not.
shadow_once_tree="${fixture_root}/once-shadow-tree"
printf '     0x2000003 (has no name): ("wxwork.exe" "com.qq.weixin.work.deepin")  312x486+64+64  +64+64\n' \
    > "${shadow_once_tree}"
MOCK_SHADOW_TREE_FILE="${shadow_once_tree}" \
MOCK_CLIENT_LIST='0x2000001, 0x2000003' \
    run_activation_check
grep -Fxq -- '--cleanup' "${cleanup_log}"
[[ "$(wc -l < "${cleanup_log}")" == 1 ]]

rm -f -- "${cleanup_log}"
MOCK_ACTIVE_WINDOW=0x0 run_activation_check
[[ ! -e "${cleanup_log}" ]]
MOCK_MAIN_CLASS=another-app run_activation_check
[[ ! -e "${cleanup_log}" ]]
MOCK_WINDOW_TYPE=_NET_WM_WINDOW_TYPE_DIALOG run_activation_check
[[ ! -e "${cleanup_log}" ]]

wait_for_line() {
    local expected="$1"
    local path="$2"

    for _attempt in {1..100}; do
        if [[ -f "${path}" ]] && grep -Fxq -- "${expected}" "${path}"; then
            return 0
        fi
        sleep 0.05
    done
    printf '等待窗口集成事件超时：%s\n' "${expected}" >&2
    return 1
}

active_file="${fixture_root}/active-window"
client_list_file="${fixture_root}/client-list"
shadow_tree_file="${fixture_root}/shadow-tree"
shadow_owner_state_file="${fixture_root}/shadow-owner-state"
overlay_state_file="${fixture_root}/overlay-state"
cleanup_delay_file="${fixture_root}/cleanup-delay"
event_fifo="${fixture_root}/events"
printf '0x2000001\n' > "${active_file}"
printf '0x2000001\n' > "${client_list_file}"
printf '' > "${shadow_tree_file}"
printf 'IsViewable\n' > "${shadow_owner_state_file}"
printf 'IsViewable\n' > "${overlay_state_file}"
printf '' > "${cleanup_delay_file}"
printf '' > "${call_log}"
printf '' > "${cleanup_log}"
printf '' > "${tooltip_log}"
mkfifo "${event_fifo}"
exec 9<> "${event_fifo}"
MOCK_CALL_LOG="${call_log}" \
MOCK_CLEANUP_LOG="${cleanup_log}" \
MOCK_TOOLTIP_LOG="${tooltip_log}" \
MOCK_ACTIVE_FILE="${active_file}" \
MOCK_CLIENT_LIST_FILE="${client_list_file}" \
MOCK_SHADOW_TREE_FILE="${shadow_tree_file}" \
MOCK_SHADOW_OWNER_STATE_FILE="${shadow_owner_state_file}" \
MOCK_OVERLAY_STATE_FILE="${overlay_state_file}" \
MOCK_CLEANUP_DELAY_FILE="${cleanup_delay_file}" \
MOCK_EVENT_FIFO="${event_fifo}" \
MOCK_FULLSCREEN=0 \
WECOM_CLEANUP_SHADOW=1 \
WECOM_ORPHAN_SHADOW_COOLDOWN_SECONDS=2 \
PATH="${mock_bin}:${PATH}" \
    bash "${manager_dir}/manage-wecom-titlebar-overlay.sh" \
    > "${fixture_root}/activation-events.log" &
manager_pid=$!

wait_for_count() {
    local expected="$1"
    local path="$2"

    for _attempt in {1..100}; do
        if [[ -f "${path}" && "$(wc -l < "${path}")" == "${expected}" ]]; then
            return 0
        fi
        sleep 0.05
    done
    printf '等待计数超时：path=%s expected=%s actual=%s\n' \
        "${path}" "${expected}" "$(wc -l < "${path}" 2>/dev/null || printf 0)" >&2
    return 1
}

# Staying on the main window with no managed shadow windows must not launch
# any Wine shadow probe.
printf 'same-active-window\n' >&9
sleep 1.2
[[ "$(wc -l < "${cleanup_log}")" == 0 ]]

# Staying inside WeCom while a managed shadow's owner is still visible does not
# trigger cleanup; once the owner becomes unmapped, cleanup runs once, stays
# quiet within cooldown, and retries after cooldown if still lingering.
printf '     0x2000003 (has no name): ("wxwork.exe" "com.qq.weixin.work.deepin")  312x486+64+64  +64+64\n' \
    > "${shadow_tree_file}"
printf '0x2000001, 0x2000003\n' > "${client_list_file}"
printf 'shadow-opened\n' >&9
sleep 0.8
[[ "$(wc -l < "${cleanup_log}")" == 0 ]]

printf 'IsUnMapped\n' > "${shadow_owner_state_file}"
printf 'menu-closed\n' >&9
wait_for_count 1 "${cleanup_log}"
sleep 0.6
[[ "$(wc -l < "${cleanup_log}")" == 1 ]]

# Cooldown expiry retries an unclosed orphan shadow.
wait_for_count 2 "${cleanup_log}"

# Once the shadow leaves the client list, its dedup entry clears so a fresh
# orphan instance triggers immediately without waiting for cooldown.
printf '' > "${shadow_tree_file}"
printf '0x2000001\n' > "${client_list_file}"
printf 'shadow-cleared\n' >&9
sleep 0.7
printf '     0x2000003 (has no name): ("wxwork.exe" "com.qq.weixin.work.deepin")  312x486+64+64  +64+64\n' \
    > "${shadow_tree_file}"
printf '0x2000001, 0x2000003\n' > "${client_list_file}"
printf 'shadow-reappeared\n' >&9
wait_for_count 3 "${cleanup_log}"

printf '' > "${shadow_tree_file}"
printf '0x2000001\n' > "${client_list_file}"
printf 'shadow-cleared-again\n' >&9
sleep 0.7

# When a new WeCom subwindow maps above the still-active main window before
# focus finishes transferring, never raise the main window back over it.
printf '0x2000001, 0x2000005\n' > "${client_list_file}"
printf 'wecom-subwindow-mapped-before-focus\n' >&9
sleep 0.7
if grep -Fq 'xdotool windowraise 0x2000001' "${call_log}"; then
    printf '不应把主窗口抬升覆盖刚弹出的企业微信子窗口。\n' >&2
    exit 1
fi

# Moving focus from WeCom main window to a WeCom subwindow (e.g. preview)
# hides the maximized titlebar overlay and raises the subwindow if KWin left
# it stacked behind the main window, without triggering focus-leave cleanup.
printf '0x2000005, 0x2000003, 0x2000001\n' > "${client_list_file}"
printf '0x2000005\n' > "${active_file}"
printf 'wecom-subwindow-active-occluded\n' >&9
wait_for_line 'xdotool windowunmap 0x2000002' "${call_log}"
wait_for_line 'xdotool windowraise 0x2000005' "${call_log}"
sleep 0.7
[[ "$(grep -Fc 'xdotool windowraise 0x2000005' "${call_log}")" == 1 ]]
[[ "$(wc -l < "${cleanup_log}")" == 3 ]]
[[ "$(wc -l < "${tooltip_log}")" == 0 ]]

# Leaving WeCom with no managed shadow present triggers tooltip cleanup only
# (zero wasted Wine shadow probes); when a shadow candidate is present on leave,
# shadow cleanup runs as well.
printf '0x2000001, 0x2000005\n' > "${client_list_file}"
printf '0x0\n' > "${active_file}"
printf 'other-active-window-no-shadow\n' >&9
wait_for_count 1 "${tooltip_log}"
sleep 0.7
[[ "$(wc -l < "${cleanup_log}")" == 3 ]]

# Once the subwindow is already stacked above the main window (with only its
# DIALOG shadow above it), re-entering it must not issue another windowraise.
printf '0x2000001, 0x2000005, 0x2000003\n' > "${client_list_file}"
printf '0x2000005\n' > "${active_file}"
printf 'wecom-subwindow-active-on-top\n' >&9
sleep 0.7
[[ "$(grep -Fc 'xdotool windowraise 0x2000005' "${call_log}")" == 1 ]]

# Leaving while a managed shadow candidate is present runs both tooltip and shadow cleanup.
printf '     0x2000003 (has no name): ("wxwork.exe" "com.qq.weixin.work.deepin")  312x486+64+64  +64+64\n' \
    > "${shadow_tree_file}"
printf 'IsViewable\n' > "${shadow_owner_state_file}"
printf '0x0\n' > "${active_file}"
printf 'other-active-window-with-shadow\n' >&9
wait_for_count 4 "${cleanup_log}"
wait_for_count 2 "${tooltip_log}"

# Switching back to WeCom main window with a shadow candidate restores the
# overlay and runs cleanup. If an orphan shadow appears while that cleanup is
# still running, it must not be marked checked prematurely and must trigger
# once the running check finishes.
printf '0.6\n' > "${cleanup_delay_file}"
printf '0x2000001, 0x2000003\n' > "${client_list_file}"
printf '0x2000001\n' > "${active_file}"
printf 'wecom-active-window\n' >&9
wait_for_line 'xdotool windowmap 0x2000002' "${call_log}"
printf 'IsUnMapped\n' > "${shadow_owner_state_file}"
printf 'orphan-while-busy\n' >&9
wait_for_count 5 "${cleanup_log}"
printf '' > "${cleanup_delay_file}"
wait_for_count 6 "${cleanup_log}"
kill "${manager_pid}"
wait "${manager_pid}"
manager_pid=''
exec 9>&-

printf '企业微信主窗口激活、子窗切换、失焦与孤儿阴影清理触发测试通过。\n'
