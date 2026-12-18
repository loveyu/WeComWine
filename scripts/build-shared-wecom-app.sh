#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
PROJECT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"
source "${PROJECT_DIR}/flatpak/shared-wine.conf"
APP_ID="io.github.loveyu.WeComWine.Deepin"
APP_BRANCH="stable-25.08"
SOURCE_DIR="$(flatpak info --user --show-location "${APP_ID}//${APP_BRANCH}")"
CACHE_ROOT="${SHARED_WINE_CACHE_DIR:-${XDG_CACHE_HOME:-${HOME}/.cache}/shared-wine-flatpak}"
LOCAL_REPO="${WECOM_SHARED_APP_REPO:-${XDG_DATA_HOME:-${HOME}/.local/share}/wecom-flatpak-poc/deepin-flatpak-repo}"

if ! flatpak info --user "runtime/${SHARED_WINE_ID}//${SHARED_WINE_BRANCH}" >/dev/null 2>&1; then
    "${SCRIPT_DIR}/build-shared-wine-runtime.sh"
fi
mkdir -p "${CACHE_ROOT}"
exec 9> "${CACHE_ROOT}/wecom-app.lock"
flock -n 9 || exit 75
APP_DIR="$(mktemp -d "${CACHE_ROOT}/wecom-app.XXXXXX")"
bundle_tmp=''
cleanup() {
    rm -rf -- "${APP_DIR}" "${bundle_tmp}"
}
trap cleanup EXIT
cp -a --reflink=auto "${SOURCE_DIR}/files" "${APP_DIR}/files"
cp -a "${SOURCE_DIR}/metadata" "${APP_DIR}/metadata"
# 已安装部署可能仍带旧菜单词，重建应用层时使用当前源码中的启动文件。
install -m 0644 "${PROJECT_DIR}/desktop/${APP_ID}.desktop" \
    "${APP_DIR}/files/share/applications/${APP_ID}.desktop"
install -m 0644 "${PROJECT_DIR}/flatpak/${APP_ID}.metainfo.xml" \
    "${APP_DIR}/files/share/metainfo/${APP_ID}.metainfo.xml"
python3 "${SCRIPT_DIR}/generate-appstream-catalog.py" \
    "${PROJECT_DIR}/flatpak/${APP_ID}.metainfo.xml" \
    "${APP_DIR}/files/share/app-info/xmls/${APP_ID}.xml.gz"
install -m 0755 "${SCRIPT_DIR}/deepin-wine-wrapper.sh" "${APP_DIR}/files/bin/deepin-wine"
install -m 0755 "${SCRIPT_DIR}/run-deepin-package.sh" "${APP_DIR}/files/bin/wecom-deepin"
install -m 0755 "${SCRIPT_DIR}/wecom-host-open.sh" "${APP_DIR}/files/bin/wecom-host-open"
install -m 0644 "${SCRIPT_DIR}/wecom-proxy-environment.sh" "${APP_DIR}/files/bin/wecom-proxy-environment.sh"
install -m 0755 "${SCRIPT_DIR}/initialize-deepin-prefix.sh" "${APP_DIR}/files/share/wecom-deepin/initialize-prefix.sh"
install -m 0755 "${SCRIPT_DIR}/migrate-deepin-prefix-to-wine11.sh" "${APP_DIR}/files/share/wecom-deepin/migrate-prefix-to-wine11.sh"
install -m 0755 "${SCRIPT_DIR}/migrate-deepin-prefix-to-wine10.sh" "${APP_DIR}/files/share/wecom-deepin/migrate-prefix-to-wine10.sh"
install -m 0755 "${SCRIPT_DIR}/configure-emoji-font.sh" "${APP_DIR}/files/share/wecom-deepin/configure-emoji-font.sh"
install -m 0755 "${SCRIPT_DIR}/configure-host-file-open.sh" "${APP_DIR}/files/share/wecom-deepin/configure-host-file-open.sh"
install -m 0755 "${SCRIPT_DIR}/patch-wecom-cef.sh" "${APP_DIR}/files/share/wecom-deepin/patch-wecom-cef.sh"
install -m 0755 "${SCRIPT_DIR}/prepare-deepin-runtime.sh" "${APP_DIR}/files/share/wecom-deepin/prepare-runtime.sh"
"${SCRIPT_DIR}/bundle-host-integration.sh" "${APP_DIR}"
"${SCRIPT_DIR}/use-shared-wine-runtime.sh" "${APP_DIR}"
flatpak build-finish --talk-name=org.freedesktop.Flatpak "${APP_DIR}"
flatpak build-export --disable-fsync --update-appstream \
    --subject="WeCom application layer with shared Deepin Wine ${SHARED_WINE_BRANCH}" \
    "${LOCAL_REPO}" "${APP_DIR}" "${APP_BRANCH}"
flatpak remote-add --user --if-not-exists --no-gpg-verify \
    wecom-deepin-local "file://${LOCAL_REPO}"
flatpak remote-modify --user --url="file://${LOCAL_REPO}" wecom-deepin-local
flatpak install --user --noninteractive -y --reinstall --no-deps --no-related \
    wecom-deepin-local "${APP_ID}//${APP_BRANCH}"
app_commit="$(flatpak info --user --show-commit "${APP_ID}//${APP_BRANCH}")"
artifact_dir="${PROJECT_DIR}/artifacts/deepin-private"
mkdir -p "${artifact_dir}"
bundle="${artifact_dir}/${APP_ID}-host-integration-${app_commit:0:12}-x86_64.flatpak"
bundle_tmp="${bundle}.tmp.$$"
flatpak build-bundle --runtime-repo=https://dl.flathub.org/repo/flathub.flatpakrepo \
    "${LOCAL_REPO}" "${bundle_tmp}" "${APP_ID}" "${APP_BRANCH}"
mv -f -- "${bundle_tmp}" "${bundle}"
bundle_tmp=''
sha256sum "${bundle}" > "${bundle}.sha256"
printf '已安装企业微信应用层；正在运行的实例会在下次启动使用共享基础包。\n'
printf '带宿主集成的 Flatpak：%s\n' "${bundle}"
