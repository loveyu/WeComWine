#!/usr/bin/env bash

set -Eeuo pipefail

: "${WINEPREFIX:?WINEPREFIX 未设置}"

readonly association_version="4"
readonly marker="${WINEPREFIX}/.host-file-open-associations"
readonly progid='WeCom.HostOpen'
readonly user_classes_key='HKEY_CURRENT_USER\Software\Classes'
readonly machine_classes_key='HKEY_LOCAL_MACHINE\Software\Classes'
readonly open_command='\"C:\\windows\\system32\\winebrowser.exe\" \"%1\"'
readonly browser_commands='/app/bin/wecom-host-open,xdg-open'

if [[ -f "${marker}" ]] && [[ "$(<"${marker}")" == "${association_version}" ]]; then
    exit 0
fi

# WeCom invokes ShellExecute when a received attachment is opened. The stock
# prefix only gives a few file types an open command, so Office files,
# archives and even images can fall through to Wine's Open With dialog.
# Route non-executable attachment formats through winebrowser; inside the
# Flatpak, xdg-open then hands the file to the desktop OpenURI portal.
#
# Wine 11's HKCR view in this prefix resolves duplicate extension keys from
# HKLM\Software\Classes before the matching HKCU value.  The stock prefix
# already registers image and archive MIME keys under HKLM, so writing only
# HKCU leaves ShellExecute on pngfile (or with no ProgID for zip).  This is a
# dedicated WeCom prefix, therefore install the effective association in the
# machine classes hive as well as the per-user hive.
# 合并为单次 regedit 导入，避免 120+ 次串行启动 reg.exe。
reg_file="$(mktemp "${WINEPREFIX}/.host-file-open.XXXXXX.reg")"
marker_tmp=''
cleanup() {
    rm -f -- "${reg_file}" "${marker_tmp}"
}
trap cleanup EXIT

{
    printf 'Windows Registry Editor Version 5.00\r\n\r\n'
    # Version 1 accidentally escaped the shell variables after the registry path
    # separator. Remove those literal keys before writing the corrected entries.
    printf '[-HKEY_CURRENT_USER\\Software\\Classes${progid}]\r\n'
    printf '[-HKEY_CURRENT_USER\\Software\\Classes${extension}]\r\n\r\n'

    for classes_key in "${user_classes_key}" "${machine_classes_key}"; do
        printf '[%s\\%s]\r\n@="宿主系统默认应用"\r\n\r\n' \
            "${classes_key}" "${progid}"
        printf '[%s\\%s\\shell\\open\\command]\r\n@="%s"\r\n\r\n' \
            "${classes_key}" "${progid}" "${open_command}"
    done

    printf '[HKEY_CURRENT_USER\\Software\\Wine\\WineBrowser]\r\n'
    printf '"Browsers"="%s"\r\n\r\n' "${browser_commands}"

    for extension in \
        .doc .docx .docm .dot .dotx \
        .xls .xlsx .xlsm .xlsb .csv \
        .ppt .pptx .pptm .pps .ppsx \
        .pdf .txt .rtf .md .odt .ods .odp .wps .et .dps \
        .zip .rar .7z .tar .gz .bz2 .xz \
        .jpg .jpeg .png .gif .bmp .webp .svg .tif .tiff \
        .mp3 .wav .ogg .flac .m4a \
        .mp4 .mkv .avi .mov .webm .wmv \
        .eml .ics .json .xml .html .htm; do
        for classes_key in "${user_classes_key}" "${machine_classes_key}"; do
            printf '[%s\\%s]\r\n@="%s"\r\n\r\n' \
                "${classes_key}" "${extension}" "${progid}"
        done
    done
} > "${reg_file}"

/app/bin/deepin-wine regedit /S "${reg_file}" >/dev/null
if command -v timeout >/dev/null 2>&1; then
    timeout 3m /app/deepin-wine10-stable/bin/wineserver --wait
else
    /app/deepin-wine10-stable/bin/wineserver --wait
fi

marker_tmp="$(mktemp "${marker}.tmp.XXXXXX")"
printf '%s\n' "${association_version}" > "${marker_tmp}"
mv -f -- "${marker_tmp}" "${marker}"
marker_tmp=''
