#!/usr/bin/env bash

set -Eeuo pipefail

: "${WINEPREFIX:?WINEPREFIX 未设置}"

readonly engine_root="/app/deepin-wine10-stable"
readonly engine_marker="${WINEPREFIX}/.wine-engine"
readonly engine_version="deepin-wine-10.14"
readonly wine11_engine_version="wine-11.0-portal"
readonly windows_dir="${WINEPREFIX}/drive_c/windows"
readonly backup_dir="${WINEPREFIX}/.wine10-migration-backup"
reuse_existing_backup=0

for required_path in \
    "${engine_root}/bin/wine" \
    "${engine_root}/bin/wineserver" \
    "${engine_root}/lib/wine/x86_64-unix/ntdll.so" \
    "${WINEPREFIX}/system.reg" \
    "${windows_dir}/system32" \
    "${windows_dir}/syswow64"; do
    if [[ ! -e "${required_path}" ]]; then
        printf 'Deepin Wine 10 前缀切换缺少必要文件：%s\n' \
            "${required_path}" >&2
        exit 65
    fi
done

if [[ -f "${engine_marker}" ]] && \
   [[ "$(<"${engine_marker}")" == "${engine_version}" ]]; then
    exit 0
fi

if [[ -e "${backup_dir}" ]]; then
    if [[ ! -L "${backup_dir}" ]] && \
       [[ -d "${backup_dir}/system32" ]] && \
       [[ -d "${backup_dir}/syswow64" ]] && \
       [[ -f "${backup_dir}/wine-engine" ]] && \
       [[ "$(<"${backup_dir}/wine-engine")" == "${wine11_engine_version}" ]] && \
       [[ -f "${engine_marker}" ]] && \
       [[ "$(<"${engine_marker}")" == "${wine11_engine_version}" ]]; then
        reuse_existing_backup=1
    else
        printf '检测到无法安全复用的 Deepin Wine 10 前缀迁移备份：%s\n' \
            "${backup_dir}" >&2
        exit 73
    fi
fi

backup_tmp=''
cleanup_backup_tmp() {
    [[ -n "${backup_tmp}" ]] && rm -rf -- "${backup_tmp}"
}

if (( reuse_existing_backup == 0 )); then
    "${engine_root}/bin/wineserver" -k >/dev/null 2>&1 || true
    /app/bin/wineserver -k >/dev/null 2>&1 || true
    backup_tmp="${backup_dir}.tmp.$$"
    rm -rf -- "${backup_tmp}"
    trap cleanup_backup_tmp EXIT
    install -d "${backup_tmp}"
    cp -a "${windows_dir}/system32" "${backup_tmp}/system32"
    cp -a "${windows_dir}/syswow64" "${backup_tmp}/syswow64"
    if [[ -f "${engine_marker}" ]]; then
        cp -a "${engine_marker}" "${backup_tmp}/wine-engine"
    fi
    mv -T "${backup_tmp}" "${backup_dir}"
    backup_tmp=''
    trap - EXIT
fi

rollback_migration() {
    local restore_s32="${windows_dir}/system32.restore.$$"
    local restore_s64="${windows_dir}/syswow64.restore.$$"

    trap - ERR
    "${engine_root}/bin/wineserver" -k >/dev/null 2>&1 || true
    rm -rf -- "${restore_s32}" "${restore_s64}"
    if cp -a "${backup_dir}/system32" "${restore_s32}" && \
       cp -a "${backup_dir}/syswow64" "${restore_s64}"; then
        rm -rf -- "${windows_dir}/system32" "${windows_dir}/syswow64"
        mv -T "${restore_s32}" "${windows_dir}/system32"
        mv -T "${restore_s64}" "${windows_dir}/syswow64"
    fi
    if [[ -f "${backup_dir}/wine-engine" ]]; then
        cp -a "${backup_dir}/wine-engine" "${engine_marker}.tmp.$$"
        mv -f -- "${engine_marker}.tmp.$$" "${engine_marker}"
    else
        rm -f "${engine_marker}"
    fi
}
trap rollback_migration ERR

# A Wine 11 migration leaves builtin links under /app/lib/wine.  Point only
# those generated links back to the complete Deepin engine; user data and
# native application DLLs remain untouched.  The Wine 11 migration script can
# reverse this mapping if that engine is selected again later.
while IFS= read -r -d '' link_path; do
    link_target="$(readlink -- "${link_path}")"
    case "${link_target}" in
        /app/lib/wine/*)
            relative_target="${link_target#/app/lib/wine/}"
            ln -sfn "${engine_root}/lib/wine/${relative_target}" \
                "${link_path}"
            ;;
        /opt/deepin-wine10-stable/*)
            relative_target="${link_target#/opt/deepin-wine10-stable/}"
            ln -sfn "${engine_root}/${relative_target}" "${link_path}"
            ;;
    esac
done < <(find "${windows_dir}/system32" "${windows_dir}/syswow64" \
    -type l -print0)

rm -f "${windows_dir}/system32/winedbg.exe" \
    "${windows_dir}/syswow64/winedbg.exe"
printf '%s\n' "${engine_version}" > "${engine_marker}.tmp.$$"
mv -f -- "${engine_marker}.tmp.$$" "${engine_marker}"
trap - ERR

printf '企业微信前缀已切换到 %s；Wine 11 系统目录备份已保留。\n' \
    "${engine_version}"
