#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
if [[ "${WECOM_CEF_STANDALONE:-0}" == "1" ]]; then
    : "${WECOM_CEF_ROOT:?独立模式必须设置 WECOM_CEF_ROOT}"
    : "${WECOM_CEF_STATUS_FILE:?独立模式必须设置 WECOM_CEF_STATUS_FILE}"
    STATUS_FILE="${WECOM_CEF_STATUS_FILE}"
    wxwork_root="${WECOM_CEF_ROOT}"
    write_status() {
        local status_file="$1"
        local stage="$2"
        local detail="${3:-}"
        local tmp_file=''

        mkdir -p -- "$(dirname -- "${status_file}")"
        tmp_file="$(mktemp "${status_file}.tmp.XXXXXX")"
        {
            printf 'updated_at=%s\n' "$(date --iso-8601=seconds)"
            printf 'stage=%s\n' "${stage}"
            printf 'detail=%s\n' "${detail}"
        } > "${tmp_file}"
        mv -f -- "${tmp_file}" "${status_file}"
    }
else
    source "${SCRIPT_DIR}/common.sh"
    STATUS_FILE="${STATE_DIR}/cef-compat.status"
    wxwork_root="${WECOM_CEF_ROOT:-${WINEPREFIX_HOST}/drive_c/Program Files (x86)/WXWork}"
fi
enabled="${WECOM_CEF_COMPAT_PATCH:-1}"

if [[ "${enabled}" != "0" && "${enabled}" != "1" ]]; then
    write_status "${STATUS_FILE}" "invalid-setting" \
        "WECOM_CEF_COMPAT_PATCH=${enabled}"
    printf 'WECOM_CEF_COMPAT_PATCH 只允许 0 或 1，当前值：%s\n' \
        "${enabled}" >&2
    exit 64
fi

if [[ "${enabled}" == "0" ]]; then
    write_status "${STATUS_FILE}" "disabled" "WECOM_CEF_COMPAT_PATCH=0"
    exit 0
fi

if [[ ! -d "${wxwork_root}" ]]; then
    write_status "${STATUS_FILE}" "not-installed" "root=${wxwork_root}"
    exit 0
fi

mapfile -d '' cef_candidates < <(
    find "${wxwork_root}" -mindepth 3 -maxdepth 3 -type f \
        -path '*/compatible_web/libcef.dll' -print0 | sort -zV
)
if (( ${#cef_candidates[@]} == 0 )); then
    write_status "${STATUS_FILE}" "not-found" "root=${wxwork_root}"
    exit 0
fi

# The updater can retain an older version directory.  Only patch the newest
# installed CEF; the launcher selects the same newest WXWork version.
cef_dll="${cef_candidates[${#cef_candidates[@]} - 1]}"
if [[ ! -s "${cef_dll}" ]]; then
    write_status "${STATUS_FILE}" "unsupported" "path=${cef_dll},size=0"
    printf 'CEF 兼容补丁跳过空文件：%s\n' "${cef_dll}" >&2
    exit 0
fi

cef_stat="$(stat -c '%s %Y' -- "${cef_dll}")"
cef_size="${cef_stat%% *}"
cef_mtime="${cef_stat#* }"

# 快速路径：若状态文件已记录同一文件（路径、大小、mtime 一致）且对应偏移处仍是 6 字节 NOP，
# 则直接返回，避免每次启动对 ~140 MiB 的 libcef.dll 做全量哈希与扫描。
if [[ -f "${STATUS_FILE}" ]]; then
    cached_stage="$(sed -n 's/^stage=//p' "${STATUS_FILE}" | head -n 1)"
    cached_detail="$(sed -n 's/^detail=//p' "${STATUS_FILE}" | head -n 1)"
    if [[ "${cached_stage}" == "patched" && \
          "${cached_detail}" == *"path=${cef_dll},size=${cef_size},mtime=${cef_mtime},"* ]]; then
        cached_offset="$(printf '%s\n' "${cached_detail}" | sed -n 's/.*offset=\([0-9][0-9]*\).*/\1/p')"
        if [[ -n "${cached_offset}" ]] && LC_ALL=C python3 - "${cef_dll}" "${cached_offset}" <<'PY'
import sys

path = sys.argv[1]
offset = int(sys.argv[2])
with open(path, "rb") as stream:
    stream.seek(offset)
    sys.exit(0 if stream.read(6) == b"\x90" * 6 else 1)
PY
        then
            exit 0
        fi
    fi
fi

cef_sha256="$(sha256sum "${cef_dll}" | awk '{print $1}')"

# CEF 107 protects the first .data page and then asserts that VirtualProtect
# returned PAGE_READWRITE as the old protection.  Wine can correctly return
# PAGE_WRITECOPY for the image mapping, which sends the renderer to an int3.
# Match the complete instruction shape around the assertion, require one
# unique occurrence, and patch only its conditional branch.  Relocation/IAT
# addresses and branch displacements are intentionally treated as variables
# so a normal WeCom update is not blocked by a fixed binary hash.
scan_output="$(LC_ALL=C python3 - "${cef_dll}" <<'PY'
import mmap
import re
import sys

anchor = b"\x83\xbd\x2c\xff\xff\xff\x04"
pattern = re.compile(
    rb"\x68....\xff\x15....\x85\xc0\x0f\x84...."
    rb"\x83\xbd\x2c\xff\xff\xff\x04"
    rb"(?:\x0f\x85....|\x90{6})\xff\x15....",
    re.DOTALL,
)

with open(sys.argv[1], "rb") as stream:
    with mmap.mmap(stream.fileno(), 0, access=mmap.ACCESS_READ) as data:
        pos = 0
        size = len(data)
        while True:
            hit = data.find(anchor, pos)
            if hit < 0:
                break
            pos = hit + 1
            start = hit - 19
            end = hit + 19
            if start < 0 or end > size:
                continue
            window = data[start:end]
            if pattern.fullmatch(window):
                branch_offset = start + 26
                branch = window[26:32]
                kind = "patched" if branch == b"\x90" * 6 else "original"
                print(f"{kind}:{branch_offset}")
PY
)"

matches=()
if [[ -n "${scan_output}" ]]; then
    mapfile -t matches <<< "${scan_output}"
fi
if (( ${#matches[@]} != 1 )); then
    write_status "${STATUS_FILE}" "unsupported" \
        "path=${cef_dll},size=${cef_size},mtime=${cef_mtime},sha256=${cef_sha256},matches=${#matches[@]}"
    printf 'CEF 兼容补丁未修改未知指令布局：%s（匹配数 %s）\n' \
        "${cef_dll}" "${#matches[@]}" >&2
    exit 0
fi

match_kind="${matches[0]%%:*}"
branch_offset="${matches[0]#*:}"
if [[ ! "${branch_offset}" =~ ^[0-9]+$ ]]; then
    write_status "${STATUS_FILE}" "scan-error" "result=${matches[0]}"
    exit 70
fi

if [[ "${match_kind}" == "patched" ]]; then
    write_status "${STATUS_FILE}" "patched" \
        "path=${cef_dll},size=${cef_size},mtime=${cef_mtime},sha256=${cef_sha256},offset=${branch_offset}"
    exit 0
fi
if [[ "${match_kind}" != "original" ]]; then
    write_status "${STATUS_FILE}" "scan-error" "result=${matches[0]}"
    exit 70
fi

backup_tmp=''
patched_tmp=''
cleanup_tmp() {
    rm -f -- "${backup_tmp}" "${patched_tmp}"
}
trap cleanup_tmp EXIT

backup="${cef_dll}.wecomwine-backup-${cef_sha256:0:16}"
if [[ -e "${backup}" ]]; then
    backup_sha256="$(sha256sum "${backup}" | awk '{print $1}')"
    if [[ "${backup_sha256}" != "${cef_sha256}" ]]; then
        write_status "${STATUS_FILE}" "backup-conflict" \
            "path=${backup},expected=${cef_sha256},actual=${backup_sha256}"
        printf 'CEF 原始备份摘要冲突，拒绝修改：%s\n' "${backup}" >&2
        exit 74
    fi
else
    backup_tmp="$(mktemp "${backup}.tmp.XXXXXX")"
    cp --reflink=auto --preserve=all -- "${cef_dll}" "${backup_tmp}"
    mv -f -- "${backup_tmp}" "${backup}"
    backup_tmp=''
fi

patched_tmp="$(mktemp "${cef_dll}.wecomwine-patch.XXXXXX")"
cp --reflink=auto --preserve=all -- "${cef_dll}" "${patched_tmp}"
LC_ALL=C python3 - "${patched_tmp}" "${branch_offset}" <<'PY'
import os
import sys

path = sys.argv[1]
offset = int(sys.argv[2])
with open(path, "r+b") as stream:
    stream.seek(offset)
    stream.write(b"\x90" * 6)
    stream.flush()
    os.fsync(stream.fileno())
    stream.seek(offset)
    if stream.read(6) != b"\x90" * 6:
        sys.exit(1)
PY
mv -f -- "${patched_tmp}" "${cef_dll}"
patched_tmp=''

patched_stat="$(stat -c '%s %Y' -- "${cef_dll}")"
patched_size="${patched_stat%% *}"
patched_mtime="${patched_stat#* }"
patched_sha256="$(sha256sum "${cef_dll}" | awk '{print $1}')"
write_status "${STATUS_FILE}" "patched" \
    "path=${cef_dll},size=${patched_size},mtime=${patched_mtime},sha256=${patched_sha256},offset=${branch_offset},backup=${backup}"
printf '%s patched WeCom CEF old-protection assertion path=%s offset=%s\n' \
    "$(date --iso-8601=seconds)" "${cef_dll}" "${branch_offset}"
