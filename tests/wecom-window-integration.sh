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
        elif [[ "${2:-}" == "0x2000002" ]]; then
            cat <<'DETAILS'
  Absolute upper-left X:  0
  Absolute upper-left Y:  0
  Width: 1921
  Height: 42
  Depth: 32
  Map State: IsViewable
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
        else
            exit 1
        fi
        ;;
    xprop)
        if [[ "${1:-}" == "-spy" ]]; then
            exec cat "${MOCK_EVENT_FIFO}"
        elif [[ "${1:-}" == "-root" ]]; then
            if [[ -n "${MOCK_ACTIVE_FILE:-}" ]]; then
                active_window="$(cat "${MOCK_ACTIVE_FILE}")"
            else
                active_window="${MOCK_ACTIVE_WINDOW:-0x2000001}"
            fi
            printf '_NET_ACTIVE_WINDOW(WINDOW): window id # %s\n' "${active_window}"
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
mkdir -p "${manager_dir}"
cp "${SOURCE_ROOT}/scripts/manage-wecom-titlebar-overlay.sh" "${manager_dir}/"
cat > "${manager_dir}/inspect-wecom-shadow.sh" <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail
printf '%s\n' "$*" >> "${MOCK_CLEANUP_LOG}"
EOF
chmod +x "${manager_dir}/inspect-wecom-shadow.sh"

run_activation_check() {
    MOCK_CALL_LOG="${call_log}" \
    MOCK_CLEANUP_LOG="${cleanup_log}" \
    MOCK_FULLSCREEN=0 \
    WECOM_CLEANUP_SHADOW=1 \
    PATH="${mock_bin}:${PATH}" \
        bash "${manager_dir}/manage-wecom-titlebar-overlay.sh" --once \
        > "${fixture_root}/activation.log"
}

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
event_fifo="${fixture_root}/events"
printf '0x2000001\n' > "${active_file}"
printf '' > "${call_log}"
mkfifo "${event_fifo}"
exec 9<> "${event_fifo}"
MOCK_CALL_LOG="${call_log}" \
MOCK_CLEANUP_LOG="${cleanup_log}" \
MOCK_ACTIVE_FILE="${active_file}" \
MOCK_EVENT_FIFO="${event_fifo}" \
MOCK_FULLSCREEN=0 \
WECOM_CLEANUP_SHADOW=1 \
PATH="${mock_bin}:${PATH}" \
    bash "${manager_dir}/manage-wecom-titlebar-overlay.sh" \
    > "${fixture_root}/activation-events.log" &
manager_pid=$!
wait_for_line '--cleanup' "${cleanup_log}"

# Duplicate notifications and fallback scans during one foreground stay do
# not start another cleanup. Switching away and back starts a fresh check.
printf 'same-active-window\n' >&9
sleep 3
[[ "$(wc -l < "${cleanup_log}")" == 1 ]]
printf '0x0\n' > "${active_file}"
printf 'other-active-window\n' >&9
wait_for_line 'xdotool windowunmap 0x2000002' "${call_log}"
printf '0x2000001\n' > "${active_file}"
printf 'wecom-active-window\n' >&9
for _attempt in {1..100}; do
    [[ "$(wc -l < "${cleanup_log}")" == 2 ]] && break
    sleep 0.05
done
[[ "$(wc -l < "${cleanup_log}")" == 2 ]]
kill "${manager_pid}"
wait "${manager_pid}"
manager_pid=''
exec 9>&-

printf '企业微信主窗口激活清理触发测试通过。\n'
