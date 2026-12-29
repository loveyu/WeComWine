#!/usr/bin/env bash

set -Eeuo pipefail

export LC_ALL=C

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
readonly APP_ID='io.github.loveyu.WeComWine.Deepin'
readonly PACKAGED_PROBE="${SCRIPT_DIR}/../bin/inspect-wecom-shadow.exe"
temporary_root=''
sandbox_dir=''
instance_id=''
cleanup_shadows=0

cleanup() {
    if [[ -n "${sandbox_dir}" ]]; then
        flatpak enter "${instance_id}" rm -rf -- "${sandbox_dir}" >/dev/null 2>&1 || true
    fi
    if [[ -n "${temporary_root}" ]]; then
        rm -rf -- "${temporary_root}"
    fi
}
trap cleanup EXIT
trap 'exit 143' TERM
trap 'exit 130' INT

run_probe() {
    flatpak enter "${instance_id}" env \
        DISPLAY="${DISPLAY}" XAUTHORITY=/run/flatpak/Xauthority \
        XDG_CACHE_HOME=/var/cache \
        /app/bin/deepin-wine "${sandbox_dir}/probe.exe" "$@"
}

if [[ "${1:-}" == '--help' && "$#" == 1 ]]; then
    cat <<'EOF'
用法：scripts/inspect-wecom-shadow.sh [--cleanup]

默认只读检查；--cleanup 对 owner 已失效的残留阴影发送 WM_CLOSE。
owner 仍有效但隐藏的阴影只报告，由企业微信管理其生命周期。
依赖：flatpak、xwininfo 和当前 X11 DISPLAY；源码模式另需 i686-w64-mingw32-gcc。
退出码：0=未发现残留或清理请求完成，1=只读模式发现残留，2=检查/清理失败。
EOF
    exit 0
fi
if [[ "${1:-}" == '--cleanup' && "$#" == 1 ]]; then
    cleanup_shadows=1
elif (( $# != 0 )); then
    printf '不支持的参数，请使用 --help 查看用法。\n' >&2
    exit 2
fi

required_commands=(flatpak xwininfo)
if [[ ! -f "${PACKAGED_PROBE}" ]]; then
    required_commands+=(i686-w64-mingw32-gcc)
fi
for command_name in "${required_commands[@]}"; do
    if ! command -v "${command_name}" >/dev/null 2>&1; then
        printf '缺少依赖：%s\n' "${command_name}" >&2
        exit 2
    fi
done
if [[ -z "${DISPLAY:-}" ]] || ! xwininfo -root >/dev/null 2>&1; then
    printf '无法连接当前 X11 DISPLAY。\n' >&2
    exit 2
fi

instances="$(flatpak ps --columns=instance,application)" || exit 2
mapfile -t instance_ids < <(awk -v app_id="${APP_ID}" '$2 == app_id { print $1 }' <<< "${instances}")
if (( ${#instance_ids[@]} == 0 )); then
    printf '企业微信 Deepin Flatpak 未运行，无法检查。\n' >&2
    exit 2
fi

# 只在当前实例内运行查询程序，不另起企业微信或创建 Wine 前缀。
temporary_root="$(mktemp -d)" || exit 2
if [[ -f "${PACKAGED_PROBE}" ]]; then
    cp "${PACKAGED_PROBE}" "${temporary_root}/probe.exe"
else
    i686-w64-mingw32-gcc -O2 -s -Wall -Wextra -Werror \
        "${SCRIPT_DIR}/inspect-wecom-shadow.c" \
        -o "${temporary_root}/probe.exe" -luser32 || exit 2
fi

collect_viewable_managed_xids() {
    local output=''
    local xid=''
    local details=''

    command -v xprop >/dev/null 2>&1 || return 0
    output="$(xprop -root _NET_CLIENT_LIST_STACKING 2>/dev/null || true)"
    while IFS= read -r xid; do
        [[ -n "${xid}" ]] || continue
        details="$(xwininfo -id "${xid}" 2>/dev/null)" || continue
        if [[ "${details}" == *"Map State: IsViewable"* ]]; then
            printf '%s\n' "${xid}"
        fi
    done < <(awk '/^_NET_CLIENT_LIST_STACKING\(/ {
        line = $0
        while (match(line, /0x[0-9a-fA-F]+/)) {
            id = tolower(substr(line, RSTART, RLENGTH))
            if (!seen[id]++) print id
            line = substr(line, RSTART + RLENGTH)
        }
    }' <<< "${output}")
}

found=0
close_requested=0
mapfile -t viewable_managed_xids < <(
    if (( cleanup_shadows != 0 )); then
        collect_viewable_managed_xids
    fi
)
for instance_id in "${instance_ids[@]}"; do
    sandbox_dir="$(flatpak enter "${instance_id}" mktemp -d /tmp/wecom-shadow.XXXXXX)" || exit 2
    flatpak enter "${instance_id}" sh -c 'cat > "$1"' sh \
        "${sandbox_dir}/probe.exe" < "${temporary_root}/probe.exe" || exit 2
    if (( cleanup_shadows != 0 && ${#viewable_managed_xids[@]} > 0 )); then
        # 单次 Wine 进程内只对宿主已确认 IsViewable 的 XID 白名单完成复核并关闭，
        # 避免发现残留阴影时串行启动两次 32 位 Wine 进程拖慢关窗响应。
        run_probe --cleanup-xids "${viewable_managed_xids[@]}" > "${temporary_root}/windows.txt" || exit 2
        tr -d '\r' < "${temporary_root}/windows.txt" > "${temporary_root}/results.txt"
        if ! grep -Fxq 'scan-complete' "${temporary_root}/results.txt"; then
            printf 'Wine 窗口查询未完成。\n' >&2
            exit 2
        fi
        while read -r col1 col2 col3 col4 col5 col6 col7 col8 col9; do
            [[ -n "${col1}" && "${col1}" != 'scan-complete' ]] || continue
            if [[ "${col1}" == 'close-requested' ]]; then
                printf 'shadow-cleanup: close-requested xid=%s hwnd=%s reason=%s\n' \
                    "${col2}" "${col3}" "${col4}"
                close_requested=$(( close_requested + 1 ))
                continue
            fi
            printf 'instance=%s xid=%s hwnd=%s pid=%s class=PerryShadowWnd owner=%s reason=%s geometry=%sx%s%+d%+d\n' \
                "${instance_id}" "${col1}" "${col2}" "${col3}" "${col4}" \
                "${col9}" "${col7}" "${col8}" "${col5}" "${col6}"
            found=$(( found + 1 ))
        done < "${temporary_root}/results.txt"
    else
        run_probe > "${temporary_root}/windows.txt" || exit 2
        tr -d '\r' < "${temporary_root}/windows.txt" > "${temporary_root}/results.txt"
        # flatpak enter 在本机不透传 Wine 子进程的非零退出码，需核对完成标记。
        if ! grep -Fxq 'scan-complete' "${temporary_root}/results.txt"; then
            printf 'Wine 窗口查询未完成。\n' >&2
            exit 2
        fi

        while read -r xid hwnd pid owner x y width height reason; do
            [[ -n "${xid}" && "${xid}" != 'scan-complete' ]] || continue
            # Win32 可见标记与 X11 映射可能不同步，只报告屏幕上仍映射的阴影。
            details="$(xwininfo -id "${xid}" 2>/dev/null)" || continue
            if ! grep -Eq 'Map State: IsViewable$' <<< "${details}"; then
                continue
            fi
            printf 'instance=%s xid=%s hwnd=%s pid=%s class=PerryShadowWnd owner=%s reason=%s geometry=%sx%s%+d%+d\n' \
                "${instance_id}" "${xid}" "${hwnd}" "${pid}" "${owner}" \
                "${reason}" "${width}" "${height}" "${x}" "${y}"
            found=$(( found + 1 ))
            if (( cleanup_shadows != 0 )) && [[ "${reason}" == 'owner-invalid' ]]; then
                # HWND/XID 和 owner 状态由同一个 Wine 查询程序在关闭前再次确认。
                close_result="$(run_probe --close "${hwnd}" "${xid}")" || exit 2
                close_result="${close_result//$'\r'/}"
                if [[ "${close_result}" == 'close-requested' ]]; then
                    printf 'shadow-cleanup: close-requested xid=%s hwnd=%s reason=%s\n' \
                        "${xid}" "${hwnd}" "${reason}"
                    close_requested=$(( close_requested + 1 ))
                elif [[ "${close_result}" != 'close-skipped' ]]; then
                    printf '残留阴影关闭请求失败：xid=%s\n' "${xid}" >&2
                    exit 2
                fi
            fi
        done < "${temporary_root}/results.txt"
    fi

    flatpak enter "${instance_id}" rm -rf -- "${sandbox_dir}" || exit 2
    sandbox_dir=''
done

printf '发现 %d 个残留阴影窗口。\n' "${found}"
if (( cleanup_shadows != 0 )); then
    printf 'shadow-cleanup: close-requested=%d\n' "${close_requested}"
elif (( found > 0 )); then
    exit 1
fi
