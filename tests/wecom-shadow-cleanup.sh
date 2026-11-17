#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
SOURCE_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"
fixture_root="$(mktemp -d)"
trap 'rm -rf -- "${fixture_root}"' EXIT
mkdir -p "${fixture_root}/bin"

cat > "${fixture_root}/bin/mock-command" <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail

case "$(basename "$0")" in
    i686-w64-mingw32-gcc)
        while [[ "$1" != '-o' ]]; do shift; done
        : > "$2"
        ;;
    xwininfo)
        printf '  Map State: IsViewable\n'
        ;;
    flatpak)
        if [[ "$1" == 'ps' ]]; then
            printf '42\tio.github.loveyu.WeComWine.Deepin\n'
            exit 0
        fi
        [[ "$1" == 'enter' && "$2" == '42' ]]
        shift 2
        case "$1" in
            mktemp)
                mktemp -d "${MOCK_ROOT}/sandbox.XXXXXX"
                ;;
            env)
                if [[ "$*" == *' --close '* ]]; then
                    printf '%s %s\n' "${@: -2:1}" "${@: -1}" >> "${MOCK_CLOSE_LOG}"
                    printf '%s\n' "${MOCK_CLOSE_RESULT-close-requested}"
                else
                    cat "${MOCK_SCAN_FILE}"
                fi
                # Reproduce flatpak enter returning success even when the
                # native command failed or declined to close a window.
                exit 0
                ;;
            sh|rm)
                "$@"
                ;;
            *) exit 127 ;;
        esac
        ;;
    *) exit 127 ;;
esac
EOF
chmod +x "${fixture_root}/bin/mock-command"
for command_name in flatpak xwininfo i686-w64-mingw32-gcc; do
    ln -s mock-command "${fixture_root}/bin/${command_name}"
done

scan_file="${fixture_root}/scan.txt"
close_log="${fixture_root}/close.log"
cat > "${scan_file}" <<'EOF'
0x2000002 0x100be 344 0x88cf049a 822 1311 312 583 owner-invalid
0x2000003 0x100c0 344 0x100b8 100 100 504 504 owner-hidden
scan-complete
EOF

run_inspect() {
    status=0
    MOCK_ROOT="${fixture_root}" \
    MOCK_SCAN_FILE="${scan_file}" \
    MOCK_CLOSE_LOG="${close_log}" \
    DISPLAY=:test \
    PATH="${fixture_root}/bin:${PATH}" \
        bash "${SOURCE_ROOT}/scripts/inspect-wecom-shadow.sh" "$@" \
        > "${fixture_root}/stdout" 2> "${fixture_root}/stderr" || status=$?
}

run_inspect
[[ "${status}" == 1 && ! -e "${close_log}" ]]
run_inspect --cleanup
[[ "${status}" == 0 ]]
# Only the orphaned shadow receives a close request. A hidden, valid owner
# may be reused by the application and must retain its shadow window.
[[ "$(cat "${close_log}")" == '0x100be 0x2000002' ]]
grep -Fxq 'shadow-cleanup: close-requested=1' "${fixture_root}/stdout"

MOCK_CLOSE_RESULT=close-skipped run_inspect --cleanup
[[ "${status}" == 0 ]]
grep -Fxq 'shadow-cleanup: close-requested=0' "${fixture_root}/stdout"

MOCK_CLOSE_RESULT='' run_inspect --cleanup
[[ "${status}" == 2 ]]
grep -Fq '关闭请求失败' "${fixture_root}/stderr"

printf '' > "${scan_file}"
run_inspect --cleanup
[[ "${status}" == 2 ]]
grep -Fq 'Wine 窗口查询未完成' "${fixture_root}/stderr"

printf '企业微信残留阴影清理和结果校验测试通过。\n'
