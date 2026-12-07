#!/usr/bin/env bash

set -Eeuo pipefail

PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
test_root="$(mktemp -d)"
trap 'rm -rf -- "${test_root}"' EXIT
export BOOTSTRAP_TEST_ROOT="${test_root}"
mkdir -p "${test_root}/scripts" "${test_root}/state/logs"
cp "${PROJECT_DIR}/scripts/bootstrap.sh" "${test_root}/scripts/"

# 只提供 Deepin 包的边界：通用 Wine、安装器下载和远程修改均不可用。
cat > "${test_root}/scripts/common.sh" <<'EOF'
PROJECT_DIR="${BOOTSTRAP_TEST_ROOT}"
STATE_DIR="${PROJECT_DIR}/state"
LOG_DIR="${STATE_DIR}/logs"
DEEPIN_FLATPAK_APP=io.github.loveyu.WeComWine.Deepin
DEEPIN_FLATPAK_BRANCH=stable-25.08
ACTIVE_FLATPAK_APP="${DEEPIN_FLATPAK_APP}"
WINEPREFIX_HOST="${PROJECT_DIR}/prefix"
rotate_log() { :; }
write_status() { printf 'stage=%s\ndetail=%s\n' "$2" "${3:-}" > "$1"; }
flatpak() {
    case "$*" in
        "info --user ${DEEPIN_FLATPAK_APP}//${DEEPIN_FLATPAK_BRANCH}"|\
        "kill ${DEEPIN_FLATPAK_APP}") return 0 ;;
        *) printf '不应调用：flatpak %s\n' "$*" >&2; return 1 ;;
    esac
}
flatpak_wine() {
    [[ "$*" == 'bash /app/share/wecom-deepin/initialize-prefix.sh' ]]
    if [[ ! -e "${WINEPREFIX_HOST}" ]]; then
        mkdir -p "${WINEPREFIX_HOST}/drive_c/Program Files (x86)/WXWork"
        printf 'packaged-client\n' > "${WINEPREFIX_HOST}/drive_c/Program Files (x86)/WXWork/WXWork.exe"
    fi
}
EOF
cat > "${test_root}/scripts/install-user-integration.sh" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "${test_root}/scripts/install-user-integration.sh"

# 首次启动必须使用包内初始化器，不能要求用户预先运行过桌面入口。
bash "${test_root}/scripts/bootstrap.sh"
[[ "$(<"${test_root}/state/program.path")" == 'C:\Program Files (x86)\WXWork\WXWork.exe' ]]
grep -Fxq 'stage=complete' "${test_root}/state/bootstrap.status"

# 客户端升级后再次 bootstrap，保留新程序和账号数据，仍不运行通用 Wine。
program="${test_root}/prefix/drive_c/Program Files (x86)/WXWork/WXWork.exe"
printf 'updated-client\n' > "${program}"
printf 'login-data\n' > "${test_root}/prefix/user.reg"
bash "${test_root}/scripts/bootstrap.sh"
[[ "$(<"${program}")" == updated-client ]]
[[ "$(<"${test_root}/prefix/user.reg")" == login-data ]]
printf 'Deepin bootstrap 首次初始化及客户端升级保留测试通过。\n'
