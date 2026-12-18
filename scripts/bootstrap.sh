#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
source "${SCRIPT_DIR}/common.sh"

STATUS_FILE="${STATE_DIR}/bootstrap.status"
LOCK_FILE="${STATE_DIR}/bootstrap.lock"
LOG_FILE="${LOG_DIR}/bootstrap.log"

exec 9> "${LOCK_FILE}"
if ! flock -n 9; then
    printf '%s bootstrap already running\n' "$(date --iso-8601=seconds)" >> "${LOG_FILE}" 2>&1
    exit 0
fi

rotate_log "${LOG_FILE}"
exec >> "${LOG_FILE}" 2>&1

write_state_file() {
    local target="$1"
    local content="$2"

    if declare -F write_atomic_file >/dev/null 2>&1; then
        write_atomic_file "${target}" "${content}"
        return
    fi

    local tmp_file=''
    mkdir -p -- "$(dirname -- "${target}")"
    tmp_file="$(mktemp "${target}.tmp.XXXXXX")"
    printf '%s' "${content}" > "${tmp_file}"
    mv -f -- "${tmp_file}" "${target}"
}

wait_wineserver() {
    if command -v timeout >/dev/null 2>&1; then
        timeout 5m flatpak_wine wineserver --wait
    else
        flatpak_wine wineserver --wait
    fi
}

find_wxwork_host() {
    local default_path="${WINEPREFIX_HOST}/drive_c/Program Files (x86)/WXWork/WXWork.exe"
    if [[ -f "${default_path}" ]]; then
        printf '%s\n' "${default_path}"
        return 0
    fi
    find "${WINEPREFIX_HOST}/drive_c" -type f -iname 'WXWork.exe' -print -quit 2>/dev/null || true
}

on_error() {
    local exit_code="$?"
    local line_number="${BASH_LINENO[0]:-unknown}"

    write_status "${STATUS_FILE}" "failed" "exit=${exit_code},line=${line_number}"
    printf '%s bootstrap failed: exit=%s line=%s\n' \
        "$(date --iso-8601=seconds)" "${exit_code}" "${line_number}"
    exit "${exit_code}"
}

trap on_error ERR

printf '%s bootstrap start\n' "$(date --iso-8601=seconds)"

if [[ "${ACTIVE_FLATPAK_APP}" == "${DEEPIN_FLATPAK_APP}" ]]; then
    # The Deepin package owns its prefix and matching Wine 10 engine. Generic
    # wineboot can auto-start WeCom under Wine 11 and bypass the clipboard fix.
    write_status "${STATUS_FILE}" "initialize-prefix" "${DEEPIN_FLATPAK_APP}"
    flatpak info --user "${DEEPIN_FLATPAK_APP}//${DEEPIN_FLATPAK_BRANCH}"
    flatpak_wine bash /app/share/wecom-deepin/initialize-prefix.sh
else
    write_status "${STATUS_FILE}" "install-flatpak" "${FLATPAK_REF}"
    if ! flatpak remotes --user --columns=name | grep -Fxq "${FLATPAK_REMOTE}"; then
        flatpak remote-add \
            --user \
            --if-not-exists \
            --gpg-import="${FLATPAK_GPG_KEY}" \
            "${FLATPAK_REMOTE}" \
            "${FLATPAK_REMOTE_URL}"
    fi
    flatpak remote-modify --user --url="${FLATPAK_REMOTE_URL}" "${FLATPAK_REMOTE}"

    if [[ "${ACTIVE_FLATPAK_APP}" != "${PORTAL_FLATPAK_APP}" ]]; then
        if ! flatpak info --user "${FLATPAK_REF}" >/dev/null 2>&1; then
            flatpak install --user --noninteractive -y --no-deps --no-related \
                "${FLATPAK_REMOTE}" "${FLATPAK_REF}"
        fi
        flatpak info --user "${FLATPAK_REF}"
    fi

    for extension_ref in "${FLATPAK_GECKO_REF}" "${FLATPAK_MONO_REF}"; do
        if ! flatpak info --user "${extension_ref}" >/dev/null 2>&1; then
            flatpak install --user --noninteractive -y --no-deps --no-related \
                "${FLATPAK_REMOTE}" "${extension_ref}"
        fi
    done

    write_status "${STATUS_FILE}" "download-installer" "${WECOM_VERSION}"
    if [[ -f "${WECOM_INSTALLER_HOST}" ]]; then
        actual_sha256="$(sha256sum "${WECOM_INSTALLER_HOST}" | awk '{print $1}')"
        if [[ "${actual_sha256}" != "${WECOM_SHA256}" ]]; then
            quarantine_path="${WECOM_INSTALLER_HOST}.invalid.$(date +%s)"
            mv "${WECOM_INSTALLER_HOST}" "${quarantine_path}"
            printf 'moved invalid installer to %s\n' "${quarantine_path}"
        fi
    fi

    if [[ ! -f "${WECOM_INSTALLER_HOST}" ]]; then
        installer_part="${WECOM_INSTALLER_HOST}.part"
        curl \
            --fail \
            --location \
            --continue-at - \
            --retry 20 \
            --retry-all-errors \
            --retry-delay 10 \
            --connect-timeout 30 \
            --speed-limit 10240 \
            --speed-time 60 \
            --output "${installer_part}" \
            "${WECOM_URL}"
        part_sha256="$(sha256sum "${installer_part}" | awk '{print $1}')"
        if [[ "${part_sha256}" != "${WECOM_SHA256}" ]]; then
            rm -f -- "${installer_part}"
            printf 'installer SHA-256 mismatch: expected=%s actual=%s\n' \
                "${WECOM_SHA256}" "${part_sha256}"
            exit 2
        fi
        mv -f -- "${installer_part}" "${WECOM_INSTALLER_HOST}"
    fi

    actual_sha256="$(sha256sum "${WECOM_INSTALLER_HOST}" | awk '{print $1}')"
    if [[ "${actual_sha256}" != "${WECOM_SHA256}" ]]; then
        printf 'installer SHA-256 mismatch: expected=%s actual=%s\n' \
            "${WECOM_SHA256}" "${actual_sha256}"
        exit 2
    fi

    write_status "${STATUS_FILE}" "initialize-prefix" "${WINEPREFIX_SANDBOX}"
    if [[ "${ACTIVE_FLATPAK_APP}" == "${PORTAL_FLATPAK_APP}" ]]; then
        flatpak_wine sh /app/share/wecom-portal-tests/configure-prefix.sh
    else
        flatpak_wine wineboot --update
        wait_wineserver
        winecfg_exit=0
        flatpak_wine winecfg -v win10 || winecfg_exit=$?
        if (( winecfg_exit != 0 )); then
            current_windows_version="$(flatpak_wine wine cmd.exe /c ver | tr -d '\r')"
            if [[ "${current_windows_version}" != *'Windows 10.0.'* ]]; then
                printf 'winecfg 设置 Windows 10 失败：exit=%s current=%s\n' \
                    "${winecfg_exit}" "${current_windows_version}" >&2
                exit "${winecfg_exit}"
            fi
            printf 'winecfg 返回 %s，但前缀已是 Windows 10，继续初始化。\n' \
                "${winecfg_exit}"
        fi
        flatpak_wine wine reg.exe add 'HKCU\Software\Wine\X11 Driver' /v UseXIM /t REG_SZ /d Y /f
        flatpak_wine wine reg.exe add 'HKCU\Software\Wine\X11 Driver' /v InputStyle /t REG_SZ /d overthespot /f
        wait_wineserver
    fi
fi

program_host="$(find_wxwork_host)"
if [[ -z "${program_host}" && "${ACTIVE_FLATPAK_APP}" != "${DEEPIN_FLATPAK_APP}" ]]; then
    write_status "${STATUS_FILE}" "install-wecom" "${WECOM_VERSION}"
    flatpak_wine wine "${WECOM_INSTALLER_HOST}" /S
    wait_wineserver
    program_host="$(find_wxwork_host)"
fi

if [[ -z "${program_host}" ]]; then
    printf 'WXWork.exe was not found below %s\n' "${WINEPREFIX_HOST}/drive_c"
    exit 3
fi

program_relative="${program_host#"${WINEPREFIX_HOST}/drive_c/"}"
program_windows="C:\\$(printf '%s' "${program_relative}" | tr '/' '\\')"
write_state_file "${STATE_DIR}/program.path" "${program_windows}"$'\n'
write_state_file "${STATE_DIR}/program.host-path" "${program_host}"$'\n'

"${PROJECT_DIR}/scripts/install-user-integration.sh"

write_status "${STATUS_FILE}" "complete" "${program_windows}"
printf '%s bootstrap complete: %s\n' "$(date --iso-8601=seconds)" "${program_windows}"
