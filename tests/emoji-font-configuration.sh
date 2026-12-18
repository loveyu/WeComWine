#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
PROJECT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"
CONFIGURATOR="${PROJECT_DIR}/scripts/configure-emoji-font.sh"
TEST_ROOT="$(mktemp -d)"

cleanup() {
    rm -rf -- "${TEST_ROOT}"
}
trap cleanup EXIT

prefix="${TEST_ROOT}/prefix"
source_font="${TEST_ROOT}/NotoEmoji-wght.ttf"
wine_mock="${TEST_ROOT}/wine-mock"
wine_log="${TEST_ROOT}/wine.log"
install -d "${prefix}/drive_c/windows/Fonts"
printf 'outline emoji font fixture\n' > "${source_font}"

printf '%s\n' \
    '#!/usr/bin/env bash' \
    'set -Eeuo pipefail' \
    'printf '\''%q '\'' "$@" >> "${WECOM_WINE_MOCK_LOG}"' \
    'printf '\''\n'\'' >> "${WECOM_WINE_MOCK_LOG}"' \
    'if [[ "${1:-}" == reg.exe && "${2:-}" == query ]]; then' \
    '    printf '\''    Tahoma    REG_MULTI_SZ    existing.ttf,Existing\r\n'\''' \
    'fi' > "${wine_mock}"
chmod 0755 "${wine_mock}"

WINEPREFIX="${prefix}" \
WECOM_EMOJI_FONT_SOURCE="${source_font}" \
WECOM_WINE_COMMAND="${wine_mock}" \
WECOM_WINE_MOCK_LOG="${wine_log}" \
    bash "${CONFIGURATOR}"

cmp "${source_font}" \
    "${prefix}/drive_c/windows/Fonts/NotoEmoji-wght.ttf"
grep -Fq 'Noto\ Emoji\ \(TrueType\)' "${wine_log}"
grep -Fq 'REG_MULTI_SZ' "${wine_log}"
grep -Fq '/v Tahoma /t REG_MULTI_SZ' "${wine_log}"
grep -Fq 'existing.ttf\,Existing\\0NotoEmoji-wght.ttf\,Noto\ Emoji' \
    "${wine_log}"
grep -Fq 'Segoe\ UI\ Emoji' "${wine_log}"

# Re-running the repair is safe and restores a damaged prefix-local copy.
printf 'damaged\n' > "${prefix}/drive_c/windows/Fonts/NotoEmoji-wght.ttf"
WINEPREFIX="${prefix}" \
WECOM_EMOJI_FONT_SOURCE="${source_font}" \
WECOM_WINE_COMMAND="${wine_mock}" \
WECOM_WINE_MOCK_LOG="${wine_log}" \
    bash "${CONFIGURATOR}"
cmp "${source_font}" \
    "${prefix}/drive_c/windows/Fonts/NotoEmoji-wght.ttf"

# reg.exe query 遭遇非“键不存在”的临时故障时，绝不能覆盖已有 Tahoma 字体回退链。
wine_fail_mock="${TEST_ROOT}/wine-fail-mock"
wine_fail_log="${TEST_ROOT}/wine-fail.log"
printf '%s\n' \
    '#!/usr/bin/env bash' \
    'set -Eeuo pipefail' \
    'printf '\''%q '\'' "$@" >> "${WECOM_WINE_MOCK_LOG}"' \
    'printf '\''\n'\'' >> "${WECOM_WINE_MOCK_LOG}"' \
    'if [[ "${1:-}" == reg.exe && "${2:-}" == query ]]; then' \
    '    printf '\''wineserver: temporary I/O failure\n'\'' >&2' \
    '    exit 2' \
    'fi' > "${wine_fail_mock}"
chmod 0755 "${wine_fail_mock}"

if WINEPREFIX="${prefix}" \
   WECOM_EMOJI_FONT_SOURCE="${source_font}" \
   WECOM_WINE_COMMAND="${wine_fail_mock}" \
   WECOM_WINE_MOCK_LOG="${wine_fail_log}" \
       bash "${CONFIGURATOR}" >/dev/null 2>&1; then
    printf 'reg.exe query 异常失败时不应继续覆盖 Tahoma SystemLink\n' >&2
    exit 1
fi
if grep -Fq '/v Tahoma /t REG_MULTI_SZ' "${wine_fail_log}"; then
    printf 'reg.exe query 失败后不应写回 Tahoma SystemLink\n' >&2
    exit 1
fi
