#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
source "${SCRIPT_DIR}/common.sh"

STATUS_FILE="${STATE_DIR}/native-richedit.status"
require_native="${WECOM_REQUIRE_NATIVE_RICHEDIT:-0}"
native_enabled="${WECOM_NATIVE_RICHEDIT:-1}"

# 与桌面入口（run-deepin-package.sh）共用同一前缀启动锁，在修改 CEF/RichEdit 前即串行化。
mkdir -p -- "$(dirname -- "${WINEPREFIX_HOST}")"
exec 9> "${WINEPREFIX_HOST}.launch.lock"
if ! flock -n 9; then
    printf '企业微信已在该前缀中运行，忽略重复启动：%s\n' "${WINEPREFIX_HOST}" >&2
    exit 0
fi
export WECOM_LAUNCH_LOCK_HELD=1

# Deepin mode keeps its packaged RichEdit and does not sync the separate Win2k
# extension. The packaged 5.0.7 client still uses the narrowly matched CEF
# protection-assertion compatibility patch.
if [[ "${ACTIVE_FLATPAK_APP}" == "${DEEPIN_FLATPAK_APP}" ]]; then
    if ! "${SCRIPT_DIR}/patch-wecom-cef.sh"; then
        printf 'Deepin 模式 CEF 兼容补丁执行失败，将保留当前程序文件继续启动。\n' >&2
    fi
    write_status "${STATUS_FILE}" "deepin-official" \
        "cef=compat,riched20=official,msftedit=official"
    exec "${SCRIPT_DIR}/run-wecom.sh"
fi

if ! "${SCRIPT_DIR}/patch-wecom-cef.sh"; then
    printf 'CEF 兼容补丁执行失败，将保留当前程序文件继续启动。\n' >&2
fi

if [[ "${native_enabled}" != "0" && "${native_enabled}" != "1" ]]; then
    write_status "${STATUS_FILE}" "invalid-setting" \
        "WECOM_NATIVE_RICHEDIT=${native_enabled}"
    printf 'WECOM_NATIVE_RICHEDIT 只允许 0 或 1，当前值：%s\n' \
        "${native_enabled}" >&2
    exit 64
fi

if [[ "${native_enabled}" == "0" ]]; then
    "${SCRIPT_DIR}/use-builtin-richedit.sh" "WECOM_NATIVE_RICHEDIT=0"
    exec "${SCRIPT_DIR}/run-wecom.sh"
fi

if flatpak info --user "${RICHEDIT_EXTENSION_ID}//${RICHEDIT_EXTENSION_BRANCH}" \
    >/dev/null 2>&1; then
    if ! "${SCRIPT_DIR}/sync-native-richedit-extension.sh"; then
        printf 'RichEdit Flatpak 扩展同步失败，将按已安装组件状态继续。\n' >&2
        if [[ "${require_native}" == "1" ]]; then
            exit 78
        fi
    fi
elif [[ "${require_native}" == "1" ]]; then
    write_status "${STATUS_FILE}" "missing-extension" \
        "ref=${RICHEDIT_EXTENSION_ID}//${RICHEDIT_EXTENSION_BRANCH}"
    printf '缺少强制依赖的 RichEdit Flatpak 扩展：%s//%s\n' \
        "${RICHEDIT_EXTENSION_ID}" "${RICHEDIT_EXTENSION_BRANCH}" >&2
    exit 78
fi

if [[ ! -f "${NATIVE_RICHEDIT_DLL_HOST}" ]]; then
    write_status "${STATUS_FILE}" "missing" "path=${NATIVE_RICHEDIT_DLL_HOST}"
    printf '未配置原生 RichEdit，外部图片粘贴可能不可用：%s\n' \
        "${NATIVE_RICHEDIT_DLL_HOST}" >&2
    if [[ "${require_native}" == "1" ]]; then
        exit 78
    fi
    "${SCRIPT_DIR}/use-builtin-richedit.sh" "native-missing"
    exec "${SCRIPT_DIR}/run-wecom.sh"
fi

actual_sha256="$(sha256sum "${NATIVE_RICHEDIT_DLL_HOST}" | awk '{print $1}')"
if [[ "${actual_sha256}" != "${NATIVE_RICHEDIT_SHA256}" ]]; then
    write_status "${STATUS_FILE}" "invalid-installed" \
        "expected=${NATIVE_RICHEDIT_SHA256},actual=${actual_sha256}"
    printf '拒绝加载摘要不匹配的原生 RichEdit：%s\n' \
        "${NATIVE_RICHEDIT_DLL_HOST}" >&2
    if [[ "${require_native}" == "1" ]]; then
        exit 78
    fi
    "${SCRIPT_DIR}/use-builtin-richedit.sh" "native-invalid"
    exec "${SCRIPT_DIR}/run-wecom.sh"
fi

write_status "${STATUS_FILE}" "enabled" \
    "path=${NATIVE_RICHEDIT_DLL_HOST},sha256=${actual_sha256}"
exec "${SCRIPT_DIR}/run-wecom-native-richedit.sh"
