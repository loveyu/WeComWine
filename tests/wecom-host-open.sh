#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
PROJECT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"
HOST_OPEN="${PROJECT_DIR}/scripts/wecom-host-open.sh"

run_fallback() {
    HOME=/home/tester \
    FLATPAK_ID=io.github.loveyu.WeComWine.Deepin \
    WINEPREFIX=/var/data/wine-wecom-deepin \
    WECOM_GDBUS_COMMAND=/usr/bin/false \
    WECOM_XDG_OPEN_COMMAND=/usr/bin/echo \
        bash "${HOST_OPEN}" "$1"
}

run_portal_fallback() {
    WECOM_DOCUMENT_PORTAL_HOST_PATH='/home/tester/Downloads/客户 文件' \
        run_fallback "$1"
}

c_result="$(run_fallback \
    'wecom-select:file:///C:/users/tester/Documents/WXWork/Cache/Image/%E9%A9%BE%E9%A9%B6%E8%AF%81.png')"
[[ "${c_result}" == \
    'file:///home/tester/.var/app/io.github.loveyu.WeComWine.Deepin/data/wine-wecom-deepin/drive_c/users/tester/Documents/WXWork/Cache/Image' ]]

z_result="$(run_portal_fallback \
    'wecom-select:file:///Z:/run/user/1000/doc/abc123/%E6%8A%A5%E5%91%8A%20%E6%9C%80%E7%BB%88%E7%89%88.zip')"
[[ "${z_result}" == \
    'file:///home/tester/Downloads/%E5%AE%A2%E6%88%B7%20%E6%96%87%E4%BB%B6' ]]

if run_fallback 'wecom-select:file:///D:/unsupported.txt' >/dev/null 2>&1; then
    printf '不支持的驱动器不应交给宿主文件管理器\n' >&2
    exit 1
fi

plain_result="$(run_fallback 'https://example.com/test')"
[[ "${plain_result}" == 'https://example.com/test' ]]

# 含空格宿主目录必须正确 percent-encode，避免 FileManager1/OpenURI 收到非法 URI。
space_home_result="$(
    HOME='/home/test user' \
    FLATPAK_ID=io.github.loveyu.WeComWine.Deepin \
    WINEPREFIX=/var/data/wine-wecom-deepin \
    WECOM_GDBUS_COMMAND=/usr/bin/false \
    WECOM_XDG_OPEN_COMMAND=/usr/bin/echo \
        bash "${HOST_OPEN}" 'wecom-select:file:///C:/users/tester/file.txt'
)"
[[ "${space_home_result}" == \
    'file:///home/test%20user/.var/app/io.github.loveyu.WeComWine.Deepin/data/wine-wecom-deepin/drive_c/users/tester' ]]

# 拒绝越出 drive_c 的路径穿越和连字符开头的选项注入。
if run_fallback 'wecom-select:file:///C:/../../../../etc/passwd' >/dev/null 2>&1; then
    printf '越界 C: 路径不应被允许\n' >&2
    exit 1
fi
if run_fallback '--help' >/dev/null 2>&1; then
    printf '连字符开头的目标不应直接透传给 xdg-open\n' >&2
    exit 1
fi
