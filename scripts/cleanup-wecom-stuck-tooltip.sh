#!/usr/bin/env bash

set -Eeuo pipefail

# 精准隐藏企业微信残留在屏幕边缘的极小无标题 override-redirect tooltip 白框
# （1.5x 缩放下实测约 40x27 物理像素 / 27x18 逻辑像素），避免挡住其他应用的点击。
# 该窗口在 KWin 中为 unmanaged（closeable=false），必须经 X11 windowunmap 隐藏。

for command_name in xwininfo xprop xdotool awk grep; do
    command -v "${command_name}" >/dev/null 2>&1 || exit 0
done

if [[ -z "${DISPLAY:-}" ]] && command -v systemctl >/dev/null 2>&1; then
    env_dump="$(systemctl --user show-environment 2>/dev/null || true)"
    for variable in DISPLAY XAUTHORITY; do
        [[ -n "${!variable:-}" ]] && continue
        value="$(sed -n "s/^${variable}=//p" <<< "${env_dump}" | head -n 1 || true)"
        [[ -n "${value}" ]] && export "${variable}=${value}"
    done
fi
[[ -n "${DISPLAY:-}" ]] || exit 0

window_tree="$(xwininfo -root -tree 2>/dev/null || true)"
[[ -n "${window_tree}" ]] || exit 0

while IFS= read -r window_id; do
    [[ -n "${window_id}" ]] || continue
    details="$(xwininfo -id "${window_id}" 2>/dev/null || true)"
    grep -Fq 'Map State: IsViewable' <<< "${details}" || continue
    grep -Fq 'Override Redirect State: yes' <<< "${details}" || continue

    props="$(LC_ALL=C.UTF-8 xprop -id "${window_id}" \
        WM_CLASS _NET_WM_NAME _NET_WM_WINDOW_TYPE 2>/dev/null || true)"
    grep -Eqi '^WM_CLASS\(STRING\) = "wxwork\.exe", "(wxwork\.exe|Wine|com\.qq\.weixin\.work\.deepin)"$' \
        <<< "${props}" || continue
    # 有标题或普通主窗口绝不隐藏。
    if grep -Eq '^_NET_WM_NAME\([^)]*\) = ".+"$' <<< "${props}"; then
        continue
    fi
    if grep -Fq '_NET_WM_WINDOW_TYPE_NORMAL' <<< "${props}"; then
        continue
    fi

    if xdotool windowunmap "${window_id}" >/dev/null 2>&1; then
        printf '已隐藏企业微信残留 tooltip 窗口：%s\n' "${window_id}"
    fi
done < <(awk '
    tolower($0) ~ /\(has no name\): \("wxwork\.exe" "(wxwork\.exe|wine|com\.qq\.weixin\.work\.deepin)"\)/ {
        split($7, dimensions, "x")
        w = dimensions[1] + 0
        h = dimensions[2] + 0
        if (w >= 10 && w <= 120 && h >= 10 && h <= 120) print $1
    }
' <<< "${window_tree}" | sort -u)
