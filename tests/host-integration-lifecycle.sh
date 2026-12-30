#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
PROJECT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"
test_root="$(mktemp -d)"
trap 'rm -rf -- "${test_root}"' EXIT
mkdir -p "${test_root}/bin" "${test_root}/runtime" "${test_root}/appdir"
chmod 0700 "${test_root}/runtime"

cat > "${test_root}/bin/systemctl" <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail
printf '%s\n' "$*" >> "${MOCK_SYSTEMCTL_LOG}"
EOF
cat > "${test_root}/bin/flatpak" <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail
case "$1" in
    list) cat "${MOCK_APPLICATIONS}" ;;
    ps) exit 0 ;;
    *) exit 127 ;;
esac
EOF
cat > "${test_root}/bin/i686-w64-mingw32-gcc" <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail
[[ "${MOCK_NO_HOST_COMPILER:-0}" != 1 ]]
while [[ "$1" != '-o' ]]; do shift; done
printf 'packaged-probe-fixture\n' > "$2"
EOF
chmod +x "${test_root}/bin/"*

export PATH="${test_root}/bin:${PATH}"
export XDG_DATA_HOME="${test_root}/data"
export XDG_CONFIG_HOME="${test_root}/config"
export XDG_STATE_HOME="${test_root}/state"
export XDG_CACHE_HOME="${test_root}/cache"
export XDG_RUNTIME_DIR="${test_root}/runtime"
export WECOM_INSTALL_ROOT="${test_root}/installed project"
export MOCK_SYSTEMCTL_LOG="${test_root}/systemctl.log"
export MOCK_APPLICATIONS="${test_root}/applications"
export WECOM_SKIP_SYSTEMD_RELOAD=0
export DISPLAY=:test
export XAUTHORITY=/test/Xauthority

bash "${PROJECT_DIR}/scripts/bundle-host-integration.sh" "${test_root}/appdir"
payload="${test_root}/appdir/files/share/wecom-host-integration"
[[ -f "${payload}/bin/inspect-wecom-shadow.exe" ]]
# 新机器从包内复制已编译的探针，不需要调用宿主编译器。
export MOCK_NO_HOST_COMPILER=1
bash "${payload}/scripts/ensure-host-integration.sh" --host > "${test_root}/install.log"
[[ "$(stat -c '%a' "${XDG_RUNTIME_DIR}")" == 700 ]]
[[ -f "${WECOM_INSTALL_ROOT}/.installed-files.json" ]]
[[ -f "${WECOM_INSTALL_ROOT}/scripts/bridge-wecom-image-clipboard.sh" ]]
[[ -f "${WECOM_INSTALL_ROOT}/scripts/bridge-wecom-image-clipboard.py" ]]
[[ -f "${WECOM_INSTALL_ROOT}/scripts/manage-wecom-window-icon.py" ]]
[[ -f "${WECOM_INSTALL_ROOT}/scripts/park-wecom-tray-container.sh" ]]
[[ -f "${WECOM_INSTALL_ROOT}/scripts/park-wecom-tray-container.py" ]]
[[ -f "${WECOM_INSTALL_ROOT}/bin/inspect-wecom-shadow.exe" ]]
[[ ! -e "${XDG_DATA_HOME}/applications/io.github.loveyu.WeComWine.desktop" ]]
grep -Fq "${WECOM_INSTALL_ROOT}/scripts/manage-wecom-host-integration.sh" \
    "${XDG_CONFIG_HOME}/systemd/user/wecom-flatpak-poc-host-integration.service"

printf '' > "${MOCK_SYSTEMCTL_LOG}"
bash "${payload}/scripts/ensure-host-integration.sh" --host > "${test_root}/repeat.log"
if grep -Fq 'enable' "${MOCK_SYSTEMCTL_LOG}"; then
    printf '未变化的 payload 不应重新安装。\n' >&2
    exit 1
fi

# 修改包内脚本及其清单，模拟 Flatpak 升级后下一次启动自动同步。
printf '\n# lifecycle-upgrade\n' >> "${payload}/scripts/bootstrap.sh"
python3 - "${payload}" <<'PY'
import hashlib
from pathlib import Path
import sys

root = Path(sys.argv[1])
name = "scripts/bootstrap.sh"
manifest = root / "host-integration.sha256"
lines = manifest.read_text().splitlines()
manifest.write_text("\n".join(
    f"{hashlib.sha256((root / name).read_bytes()).hexdigest()}  {name}"
    if line.endswith(f"  {name}") else line for line in lines
) + "\n")
PY
bash "${payload}/scripts/ensure-host-integration.sh" --host > "${test_root}/upgrade.log"
cmp "${payload}/scripts/bootstrap.sh" "${WECOM_INSTALL_ROOT}/scripts/bootstrap.sh"

# 宿主旧脚本或本地修改也必须从当前 Flatpak 恢复，不能只比较清单文件。
printf '# old bootstrap\n' > "${WECOM_INSTALL_ROOT}/scripts/bootstrap.sh"
bash "${payload}/scripts/ensure-host-integration.sh" --host > "${test_root}/repair.log" 2>&1
cmp "${payload}/scripts/bootstrap.sh" "${WECOM_INSTALL_ROOT}/scripts/bootstrap.sh"

mkdir -p "${XDG_STATE_HOME}/wine-prefix" "${XDG_DATA_HOME}/flatpak/runtime/shared-wine"
printf 'login-data\n' > "${XDG_STATE_HOME}/wine-prefix/user.txt"
printf 'shared-runtime\n' > "${XDG_DATA_HOME}/flatpak/runtime/shared-wine/keep.txt"
printf 'custom-script\n' > "${WECOM_INSTALL_ROOT}/scripts/user-extra.sh"
printf 'custom-service\n' > "${XDG_CONFIG_HOME}/systemd/user/my-other.service"

# 非法清单必须在停止服务或删除任何文件之前被拒绝。
cp "${WECOM_INSTALL_ROOT}/.installed-files.json" "${test_root}/valid-manifest.json"
python3 - "${WECOM_INSTALL_ROOT}/.installed-files.json" <<'PY'
import json
from pathlib import Path
import sys

path = Path(sys.argv[1])
manifest = json.loads(path.read_text())
manifest["files"].append(["install", "../state/wine-prefix/user.txt"])
path.write_text(json.dumps(manifest))
PY
status=0
bash "${WECOM_INSTALL_ROOT}/scripts/uninstall-user.sh" > "${test_root}/invalid.log" 2>&1 || status=$?
[[ "${status}" == 2 ]]
[[ -f "${WECOM_INSTALL_ROOT}/scripts/manage-wecom-host-integration.sh" ]]
cp "${test_root}/valid-manifest.json" "${WECOM_INSTALL_ROOT}/.installed-files.json"

# 同一集成仍被另一个企业微信应用使用时保留；最后一个应用卸载后自动清理。
printf 'io.github.loveyu.WeComWine\n' > "${MOCK_APPLICATIONS}"
status=0
timeout 1s bash "${WECOM_INSTALL_ROOT}/scripts/manage-wecom-host-integration.sh" \
    > "${test_root}/retained.log" 2>&1 || status=$?
[[ "${status}" == 124 ]]
[[ -f "${WECOM_INSTALL_ROOT}/scripts/manage-wecom-host-integration.sh" ]]
printf '' > "${MOCK_APPLICATIONS}"
env -u WECOM_INSTALL_ROOT bash "${WECOM_INSTALL_ROOT}/scripts/manage-wecom-host-integration.sh" \
    > "${test_root}/uninstall.log" 2>&1
[[ ! -e "${WECOM_INSTALL_ROOT}/.installed-files.json" ]]
[[ ! -e "${WECOM_INSTALL_ROOT}/scripts/manage-wecom-host-integration.sh" ]]
[[ ! -e "${WECOM_INSTALL_ROOT}/bin/inspect-wecom-shadow.exe" ]]
[[ ! -e "${XDG_CONFIG_HOME}/systemd/user/wecom-flatpak-poc-host-integration.service" ]]
[[ "$(cat "${XDG_STATE_HOME}/wine-prefix/user.txt")" == login-data ]]
[[ "$(cat "${XDG_DATA_HOME}/flatpak/runtime/shared-wine/keep.txt")" == shared-runtime ]]
[[ "$(cat "${WECOM_INSTALL_ROOT}/scripts/user-extra.sh")" == custom-script ]]
[[ -f "${XDG_CONFIG_HOME}/systemd/user/my-other.service" ]]
[[ "$(stat -c '%a' "${XDG_RUNTIME_DIR}")" == 700 ]]

# 源码部署允许先装宿主集成、再安装 Flatpak；不能把尚未安装误判成卸载。
WECOM_HOST_APP_ID='' bash "${payload}/scripts/install-user.sh" > "${test_root}/source-install.log"
[[ ! -e "${WECOM_INSTALL_ROOT}/.flatpak-observed" ]]
status=0
timeout 1s bash "${WECOM_INSTALL_ROOT}/scripts/manage-wecom-host-integration.sh" \
    > "${test_root}/before-flatpak.log" 2>&1 || status=$?
[[ "${status}" == 124 ]]
[[ -f "${WECOM_INSTALL_ROOT}/scripts/manage-wecom-host-integration.sh" ]]
printf 'io.github.loveyu.WeComWine.Deepin\n' > "${MOCK_APPLICATIONS}"
status=0
timeout 1s bash "${WECOM_INSTALL_ROOT}/scripts/manage-wecom-host-integration.sh" \
    > "${test_root}/observed.log" 2>&1 || status=$?
[[ "${status}" == 124 ]]
[[ -f "${WECOM_INSTALL_ROOT}/.flatpak-observed" ]]
printf '' > "${MOCK_APPLICATIONS}"
bash "${WECOM_INSTALL_ROOT}/scripts/manage-wecom-host-integration.sh" \
    > "${test_root}/source-uninstall.log" 2>&1
[[ ! -e "${WECOM_INSTALL_ROOT}/scripts/manage-wecom-host-integration.sh" ]]

printf '企业微信宿主集成首次安装、升级、卸载和数据保留测试通过。\n'
