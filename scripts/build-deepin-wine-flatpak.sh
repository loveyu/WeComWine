#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
PROJECT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"
XDG_DATA_HOME="${XDG_DATA_HOME:-${HOME}/.local/share}"
XDG_CACHE_HOME="${XDG_CACHE_HOME:-${HOME}/.cache}"

readonly APP_ID="io.github.loveyu.WeComWine.Deepin"
readonly APP_BRANCH="stable-25.08"
readonly RUNTIME_VERSION="25.08"
readonly ENGINE_VERSION="10.14deepin11"
readonly ENGINE_SHA256="a3412982cfb16d8e20d29508779ac5ad8a3b389a41737eebb7f657a1b5b9cb0f"
readonly ENGINE_URL="https://pro-store-packages.uniontech.com/appstore/pool/appstore/d/deepin-wine10-stable/deepin-wine10-stable_10.14deepin11_amd64.deb"
readonly HELPER_VERSION="5.4.10-1"
readonly HELPER_SHA256="ad23f45e60e574b1eb6bd1964cc0f54e434478e1b3114be6cdb4f0dcfc6caa41"
readonly HELPER_URL="https://pro-store-packages.uniontech.com/appstore/pool/appstore/d/deepin-wine-helper/deepin-wine-helper_5.4.10-1_amd64.deb"
readonly WECOM_VERSION="5.0.7.6005"
readonly WECOM_ADAPTER_VERSION="${WECOM_VERSION}deepin11"
readonly WECOM_ADAPTER_SHA256="227d9469f477492cb26108da2d950c225b9f5c81933968bf71891e7b3e6f08d6"
readonly WECOM_ADAPTER_URL="https://pro-store-packages.uniontech.com/appstore/pool/appstore/c/com.qq.weixin.work.deepin/com.qq.weixin.work.deepin_5.0.7.6005deepin11_amd64.deb"
readonly WECOM_ADAPTER_WININET32_SHA256="c629a1b069bf266b09d1bd41edbd2652ded5099049cb31c48f3091e4675f6984"
readonly WECOM_ADAPTER_WININET64_SHA256="ff2cf72f844e59f0430fea93e051d956fff33541871149e2fec39fc4c9b7089e"
readonly WECOM_ADAPTER_WINESERVER_SHA256="384cb295924d70b6f59f10e744b39b15c47e0f5000bf2e92acab07302859d99f"
readonly PACKAGE_DATE="20261218.3"
readonly PACKAGE_RELEASE_DATE="2026-12-18"
readonly PACKAGE_VERSION="${PACKAGE_DATE}-${WECOM_ADAPTER_VERSION}"
readonly FONT_VERSION="0.2.0-beta-3.1"
readonly FONT_PACKAGE_SHA256="fc23a97e13c0ac783b96710e2ed8e28d8aa34392cc10f3725d0e020392fb0a8a"
readonly FONT_FILE_SHA256="2420e8078af796b19a3f6ef13de527a1a91c1e7171eea115926c614ced1009b3"
readonly FONT_URL="https://community-packages.deepin.com/deepin/beige/pool/main/f/fonts-wqy-microhei/fonts-wqy-microhei_0.2.0-beta-3.1_all.deb"
readonly EMOJI_FONT_VERSION="3.003"
readonly EMOJI_FONT_COMMIT="8e44913e4ff26fc997e6856c1ec40ff4791c98c5"
readonly EMOJI_FONT_SHA256="de6c18832938afc99caf132b39d6a30a19bac7f2e812e28db2535b4608d27551"
readonly EMOJI_FONT_LICENSE_SHA256="500bb1ccf43df7bbb522112f9133a52b16e1c35e809632f5d8609b179152de5b"
readonly EMOJI_FONT_URL="https://raw.githubusercontent.com/google/fonts/${EMOJI_FONT_COMMIT}/ofl/notoemoji/NotoEmoji%5Bwght%5D.ttf"
readonly EMOJI_FONT_LICENSE_URL="https://raw.githubusercontent.com/google/fonts/${EMOJI_FONT_COMMIT}/ofl/notoemoji/OFL.txt"
readonly DEEPIN_REPO="https://community-packages.deepin.com/deepin/beige"
readonly P7ZIP_SHA256="16afa2ffee091743131a235d2662ac2d1d8263a8598f6cb1f9f71134f3c34a32"
readonly P7ZIP_FULL_SHA256="9478c2665cda8f4fe6b7916e122b66205b50012fbc11d63d7c88b9e3fca19221"
readonly LIBCAPI_SHA256="0da60d2219572f7a756adba6eb8bbfdd39efcd3445498e59dd5c72ed8c43ce4e"
readonly LIBGPHOTO_SHA256="e5f82e260738212c21d60da54bf4b686ad475aa9fcb53cdb320dad0e510ac9de"
readonly LIBGPHOTO_PORT_SHA256="b2ed825456f6c9908f59a58a60ebda36a6c07c599803f13af0345e7309d8ca22"
readonly LIBPCSCLITE_SHA256="5e8c144054ad2af3b3d362fcebe8a1d5eed84c1aec7e70310340e8ef5c10f01a"
readonly LIBSANE_SHA256="8430aa2ad6b219903d9033073cf0f80f32f7f2f0366ac56aa2153cff88467c7f"
readonly LIBXML2_SHA256="36b25f4121dd6765f49a5249a94f675139c4fbaae04be5ccc1ac3ae59f1e40c2"
readonly LIBICU74_SHA256="6e57a1e71d4e938663bfb064d370d1e8411dc5f4a5de828c24669f0dc95f6631"
readonly PORTAL_WINE_VERSION="11.0"
readonly PORTAL_WINE_BINARY_SHA256="5c9c3d3625e75e0bbf82d25b1d78020219d952c955e108564484ba42fac309c7"
readonly PORTAL_COMDLG64_DLL_SHA256="f0ae3fd9ade0d458a07d30a1a70e2443b17e0bf80abd262e78ef0bb7cbbf47ff"
readonly PORTAL_COMDLG64_SO_SHA256="27ce2bbd7ed2a7c6e29d9d1cd1c27b9058660363a35aba37e0c1af16b00c3698"
readonly PORTAL_COMDLG32_DLL_SHA256="8ff065ef5a413527854a1785225d7fcd25534dc9a667488b3cfdb22920739cfa"
readonly PORTAL_COMDLG32_SO_SHA256="b628bf22f1f571e4002110b51541445ad7253dc20a0eb25d9f6ee6d62347b7d6"
readonly PORTAL_EXPLORER64_SHA256="75a53942a5a8f599d3930b0c1db3348ffaae4b2af817615f5b55df0c2ee2a344"
readonly PORTAL_EXPLORER32_SHA256="b6331ac2a000b3d9b054996cbc49019de74bfabf42418497e43ec5657e9ce312"

CACHE_ROOT="${WECOM_DEEPIN_CACHE_DIR:-${XDG_CACHE_HOME}/wecom-flatpak-poc/deepin-engine}"
BUILD_ROOT="${WECOM_DEEPIN_BUILD_DIR:-${CACHE_ROOT}/build-${ENGINE_VERSION}-${WECOM_ADAPTER_VERSION}}"
APP_DIR="${BUILD_ROOT}/appdir"
LOCAL_REPO="${WECOM_DEEPIN_FLATPAK_REPO:-${XDG_DATA_HOME}/wecom-flatpak-poc/deepin-flatpak-repo}"
REMOTE_NAME="${WECOM_DEEPIN_FLATPAK_REMOTE:-wecom-deepin-local}"
ARTIFACT_DIR="${WECOM_DEEPIN_ARTIFACT_DIR:-${PROJECT_DIR}/artifacts/deepin-private}"
SKIP_INSTALL="${WECOM_DEEPIN_SKIP_INSTALL:-0}"
ENGINE_DEB="${WECOM_DEEPIN_ENGINE_DEB:-${CACHE_ROOT}/deepin-wine10-stable_${ENGINE_VERSION}_amd64.deb}"
HELPER_DEB="${WECOM_DEEPIN_HELPER_DEB:-${CACHE_ROOT}/deepin-wine-helper_${HELPER_VERSION}_amd64.deb}"
WECOM_ADAPTER_DEB="${WECOM_DEEPIN_WECOM_DEB:-${CACHE_ROOT}/com.qq.weixin.work.deepin_${WECOM_ADAPTER_VERSION}_amd64.deb}"
FONT_DEB="${WECOM_DEEPIN_FONT_DEB:-${CACHE_ROOT}/fonts-wqy-microhei_${FONT_VERSION}_all.deb}"
EMOJI_FONT_FILE="${WECOM_DEEPIN_EMOJI_FONT:-${CACHE_ROOT}/NotoEmoji-${EMOJI_FONT_VERSION}-wght.ttf}"
EMOJI_FONT_LICENSE_FILE="${WECOM_DEEPIN_EMOJI_FONT_LICENSE:-${CACHE_ROOT}/NotoEmoji-${EMOJI_FONT_VERSION}-OFL.txt}"
P7ZIP_DEB="${CACHE_ROOT}/p7zip_16.02+dfsg-8_amd64.deb"
P7ZIP_FULL_DEB="${CACHE_ROOT}/p7zip-full_16.02+dfsg-8_amd64.deb"
LIBCAPI_DEB="${CACHE_ROOT}/libcapi20-3_3.27-3_amd64.deb"
LIBGPHOTO_DEB="${CACHE_ROOT}/libgphoto2-6_2.5.27-1_amd64.deb"
LIBGPHOTO_PORT_DEB="${CACHE_ROOT}/libgphoto2-port12_2.5.27-1_amd64.deb"
LIBPCSCLITE_DEB="${CACHE_ROOT}/libpcsclite1_2.3.1-1_amd64.deb"
LIBSANE_DEB="${CACHE_ROOT}/libsane1_1.2.1-5deepin1+rb1_amd64.deb"
LIBXML2_DEB="${CACHE_ROOT}/libxml2_2.9.14+dfsg-1.3+rb2_amd64.deb"
LIBICU74_DEB="${CACHE_ROOT}/libicu74_74.2-1deepin1_amd64.deb"
PORTAL_WINE_FILES="${WECOM_PORTAL_WINE_FILES:-${XDG_CACHE_HOME}/wecom-flatpak-poc/portal-build/11.16-mr10060-f36314a-wecom11/appdir/files}"
PORTAL_DIALOG_BUILD="${WECOM_PORTAL_DIALOG_BUILD:-${XDG_CACHE_HOME}/wecom-flatpak-poc/portal-build/11.16-mr10060-f36314a-wecom11}"
WINE10_PORTAL_BUILD="${WECOM_DEEPIN_WINE10_PORTAL_BUILD:-${XDG_CACHE_HOME}/wecom-flatpak-poc/deepin-wine10-portal/10.14-mr10060-wine10-wecom1}"
BUNDLE_FILE="${ARTIFACT_DIR}/${APP_ID}-${PACKAGE_VERSION}-x86_64.flatpak"

require_command() {
    if ! command -v "$1" >/dev/null 2>&1; then
        printf '缺少构建命令：%s\n' "$1" >&2
        exit 69
    fi
}

download_verified() {
    local url="$1"
    local output="$2"
    local expected_sha256="$3"
    local referer="${4:-}"
    local actual_sha256=''
    local partial_file=''
    local curl_args=()

    if [[ -f "${output}" ]]; then
        actual_sha256="$(sha256sum "${output}" | awk '{print $1}')"
        if [[ "${actual_sha256}" != "${expected_sha256}" ]]; then
            printf '缓存摘要不匹配，拒绝覆盖：%s\n' "${output}" >&2
            printf '期望：%s\n实际：%s\n' "${expected_sha256}" "${actual_sha256}" >&2
            exit 65
        fi
        return
    fi

    install -d "$(dirname -- "${output}")"
    partial_file="${output}.part.$$"
    if [[ -n "${referer}" ]]; then
        curl_args+=(--referer "${referer}")
    fi
    if ! curl --fail --location --retry 10 --retry-all-errors --retry-delay 5 \
        --connect-timeout 30 "${curl_args[@]}" \
        --output "${partial_file}" "${url}"; then
        rm -f -- "${partial_file}"
        return 65
    fi
    if ! printf '%s  %s\n' "${expected_sha256}" "${partial_file}" | sha256sum --check -; then
        rm -f -- "${partial_file}"
        return 65
    fi
    mv -f -- "${partial_file}" "${output}"
}

for required_command in 7z curl dpkg-deb flatpak python3 sha256sum; do
    require_command "${required_command}"
done

WECOM_DEEPIN_WINE10_PORTAL_BUILD="${WINE10_PORTAL_BUILD}" \
    "${SCRIPT_DIR}/build-deepin-wine10-portal.sh"

for required_path in \
    "${PORTAL_WINE_FILES}/bin/wine" \
    "${PORTAL_WINE_FILES}/bin/wineserver" \
    "${PORTAL_WINE_FILES}/lib/wine/i386-unix/ntdll.so" \
    "${PORTAL_WINE_FILES}/lib/wine/x86_64-unix/ntdll.so" \
    "${PORTAL_WINE_FILES}/lib/wine/i386-windows/winebrowser.exe" \
    "${PORTAL_WINE_FILES}/lib/wine/x86_64-windows/winebrowser.exe"; do
    if [[ ! -e "${required_path}" ]]; then
        printf '缺少已验证的 Wine 11 运行文件：%s\n' "${required_path}" >&2
        exit 69
    fi
done
portal_wine_sha256="$(sha256sum "${PORTAL_WINE_FILES}/bin/wine" | awk '{print $1}')"
if [[ "${portal_wine_sha256}" != "${PORTAL_WINE_BINARY_SHA256}" ]]; then
    printf 'Wine 11 运行文件摘要不匹配：%s\n' "${portal_wine_sha256}" >&2
    exit 65
fi
if [[ "$("${PORTAL_WINE_FILES}/bin/wine" --version)" != "wine-${PORTAL_WINE_VERSION}" ]]; then
    printf 'Wine 运行版本不是已验证的 %s。\n' "${PORTAL_WINE_VERSION}" >&2
    exit 65
fi

declare -A portal_dialog_files=(
    ["${PORTAL_DIALOG_BUILD}/build64/dlls/comdlg32/x86_64-windows/comdlg32.dll"]="${PORTAL_COMDLG64_DLL_SHA256}"
    ["${PORTAL_DIALOG_BUILD}/build64/dlls/comdlg32/comdlg32.so"]="${PORTAL_COMDLG64_SO_SHA256}"
    ["${PORTAL_DIALOG_BUILD}/build32/dlls/comdlg32/i386-windows/comdlg32.dll"]="${PORTAL_COMDLG32_DLL_SHA256}"
    ["${PORTAL_DIALOG_BUILD}/build32/dlls/comdlg32/comdlg32.so"]="${PORTAL_COMDLG32_SO_SHA256}"
)
for portal_dialog_file in "${!portal_dialog_files[@]}"; do
    if [[ ! -f "${portal_dialog_file}" ]]; then
        printf '缺少已验证的 Portal 对话框模块：%s\n' \
            "${portal_dialog_file}" >&2
        exit 69
    fi
    printf '%s  %s\n' "${portal_dialog_files["${portal_dialog_file}"]}" \
        "${portal_dialog_file}" | sha256sum --check -
done

wine10_portal_dialog_files=(
    "build64/dlls/comdlg32/x86_64-windows/comdlg32.dll"
    "build64/dlls/comdlg32/comdlg32.so"
    "build32/dlls/comdlg32/i386-windows/comdlg32.dll"
    "build64/dlls/riched20/x86_64-windows/riched20.dll"
    "build32/dlls/riched20/i386-windows/riched20.dll"
    "build64/dlls/ole32/x86_64-windows/ole32.dll"
    "build32/dlls/ole32/i386-windows/ole32.dll"
)
if [[ ! -f "${WINE10_PORTAL_BUILD}/output.sha256" ]]; then
    printf '缺少 Wine 10 Portal 输出清单：%s\n' \
        "${WINE10_PORTAL_BUILD}/output.sha256" >&2
    exit 69
fi
(cd "${WINE10_PORTAL_BUILD}" && sha256sum --check "output.sha256")
for wine10_portal_dialog_file in "${wine10_portal_dialog_files[@]}"; do
    if [[ ! -f "${WINE10_PORTAL_BUILD}/${wine10_portal_dialog_file}" ]]; then
        printf '缺少已验证的 Wine 10 Portal 对话框模块：%s\n' \
            "${WINE10_PORTAL_BUILD}/${wine10_portal_dialog_file}" >&2
        exit 69
    fi
done
WINE10_PORTAL_COMDLG64_DLL_SHA256="$(sha256sum "${WINE10_PORTAL_BUILD}/${wine10_portal_dialog_files[0]}" | awk '{print $1}')"
WINE10_PORTAL_COMDLG64_SO_SHA256="$(sha256sum "${WINE10_PORTAL_BUILD}/${wine10_portal_dialog_files[1]}" | awk '{print $1}')"
WINE10_PORTAL_COMDLG32_DLL_SHA256="$(sha256sum "${WINE10_PORTAL_BUILD}/${wine10_portal_dialog_files[2]}" | awk '{print $1}')"

declare -A portal_explorer_files=(
    ["${PORTAL_DIALOG_BUILD}/build64/programs/explorer/x86_64-windows/explorer.exe"]="${PORTAL_EXPLORER64_SHA256}"
    ["${PORTAL_DIALOG_BUILD}/build32/programs/explorer/i386-windows/explorer.exe"]="${PORTAL_EXPLORER32_SHA256}"
)
for portal_explorer_file in "${!portal_explorer_files[@]}"; do
    if [[ ! -f "${portal_explorer_file}" ]]; then
        printf '缺少已验证的宿主文件管理器桥接模块：%s\n' \
            "${portal_explorer_file}" >&2
        exit 69
    fi
    printf '%s  %s\n' "${portal_explorer_files["${portal_explorer_file}"]}" \
        "${portal_explorer_file}" | sha256sum --check -
done

install -d "${CACHE_ROOT}" "$(dirname -- "${BUILD_ROOT}")"
exec 9> "${CACHE_ROOT}/deepin-build.lock"
flock -n 9 || {
    printf '另一个 Deepin Flatpak 构建正在运行：%s\n' "${CACHE_ROOT}/deepin-build.lock" >&2
    exit 75
}
download_verified "${ENGINE_URL}" "${ENGINE_DEB}" "${ENGINE_SHA256}"
download_verified "${HELPER_URL}" "${HELPER_DEB}" "${HELPER_SHA256}" \
    "https://pro-store-packages.uniontech.com/"
download_verified "${WECOM_ADAPTER_URL}" "${WECOM_ADAPTER_DEB}" "${WECOM_ADAPTER_SHA256}" \
    "https://pro-store-packages.uniontech.com/"
download_verified "${FONT_URL}" "${FONT_DEB}" "${FONT_PACKAGE_SHA256}"
download_verified "${EMOJI_FONT_URL}" "${EMOJI_FONT_FILE}" "${EMOJI_FONT_SHA256}"
download_verified "${EMOJI_FONT_LICENSE_URL}" "${EMOJI_FONT_LICENSE_FILE}" \
    "${EMOJI_FONT_LICENSE_SHA256}"
download_verified "${DEEPIN_REPO}/pool/main/p/p7zip/p7zip_16.02+dfsg-8_amd64.deb" \
    "${P7ZIP_DEB}" "${P7ZIP_SHA256}"
download_verified "${DEEPIN_REPO}/pool/main/p/p7zip/p7zip-full_16.02+dfsg-8_amd64.deb" \
    "${P7ZIP_FULL_DEB}" "${P7ZIP_FULL_SHA256}"
download_verified "${DEEPIN_REPO}/pool/main/libc/libcapi20-3/libcapi20-3_3.27-3_amd64.deb" \
    "${LIBCAPI_DEB}" "${LIBCAPI_SHA256}"
download_verified "${DEEPIN_REPO}/pool/main/libg/libgphoto2/libgphoto2-6_2.5.27-1_amd64.deb" \
    "${LIBGPHOTO_DEB}" "${LIBGPHOTO_SHA256}"
download_verified "${DEEPIN_REPO}/pool/main/libg/libgphoto2/libgphoto2-port12_2.5.27-1_amd64.deb" \
    "${LIBGPHOTO_PORT_DEB}" "${LIBGPHOTO_PORT_SHA256}"
download_verified "${DEEPIN_REPO}/pool/main/p/pcsc-lite/libpcsclite1_2.3.1-1_amd64.deb" \
    "${LIBPCSCLITE_DEB}" "${LIBPCSCLITE_SHA256}"
download_verified "${DEEPIN_REPO}/pool/main/s/sane-backends/libsane1_1.2.1-5deepin1+rb1_amd64.deb" \
    "${LIBSANE_DEB}" "${LIBSANE_SHA256}"
download_verified "${DEEPIN_REPO}/pool/main/libx/libxml2/libxml2_2.9.14+dfsg-1.3+rb2_amd64.deb" \
    "${LIBXML2_DEB}" "${LIBXML2_SHA256}"
download_verified "${DEEPIN_REPO}/pool/main/i/icu/libicu74_74.2-1deepin1_amd64.deb" \
    "${LIBICU74_DEB}" "${LIBICU74_SHA256}"

for runtime_ref in \
    "org.freedesktop.Platform//${RUNTIME_VERSION}" \
    "org.freedesktop.Sdk//${RUNTIME_VERSION}"; do
    if ! flatpak info --user "${runtime_ref}" >/dev/null 2>&1; then
        printf '缺少 Flatpak 运行时：%s\n' "${runtime_ref}" >&2
        printf '请先从已配置的远程仓库安装该运行时。\n' >&2
        exit 69
    fi
done

extract_root="$(mktemp -d "${BUILD_ROOT}.extract.XXXXXX")"
export_app_dir=''
cleanup_build_dirs() {
    rm -rf -- "${extract_root}" "${export_app_dir}"
}
trap cleanup_build_dirs EXIT
engine_extract="${extract_root}/engine"
helper_extract="${extract_root}/helper"
adapter_extract="${extract_root}/adapter"
font_extract="${extract_root}/font"
runtime_extract="${extract_root}/runtime"
appstream_catalog="${extract_root}/${APP_ID}.xml.gz"
install -d "${engine_extract}" "${helper_extract}" "${adapter_extract}" \
    "${font_extract}" "${runtime_extract}" \
    "${LOCAL_REPO}" "${ARTIFACT_DIR}"
dpkg-deb --extract "${ENGINE_DEB}" "${engine_extract}"
dpkg-deb --extract "${HELPER_DEB}" "${helper_extract}"
dpkg-deb --extract "${WECOM_ADAPTER_DEB}" "${adapter_extract}"
dpkg-deb --extract "${FONT_DEB}" "${font_extract}"
for runtime_deb in \
    "${P7ZIP_DEB}" "${P7ZIP_FULL_DEB}" "${LIBCAPI_DEB}" \
    "${LIBGPHOTO_DEB}" "${LIBGPHOTO_PORT_DEB}" "${LIBPCSCLITE_DEB}" \
    "${LIBSANE_DEB}" "${LIBXML2_DEB}" "${LIBICU74_DEB}"; do
    dpkg-deb --extract "${runtime_deb}" "${runtime_extract}"
done

engine_source="${engine_extract}/opt/deepin-wine10-stable"
helper_source="${helper_extract}/opt/deepinwine/tools"
adapter_source="${adapter_extract}/opt/apps/com.qq.weixin.work.deepin/files"
font_source="${font_extract}/usr/share/fonts/truetype/wqy/wqy-microhei.ttc"
7z t -bso0 -bsp0 "${adapter_source}/files.7z"
for required_path in \
    "${engine_source}/bin/wine" \
    "${engine_source}/lib/wine/x86_64-unix/ntdll.so" \
    "${helper_source}/gl-wine/gl-wine64" \
    "${helper_source}/gl-wine/gdid3d.reg" \
    "${adapter_source}/dlls/i386-windows/ntdll.dll" \
    "${adapter_source}/dlls/i386-windows/windowscodecs.dll" \
    "${adapter_source}/dlls/x86_64-unix/ntdll.so" \
    "${adapter_source}/dlls/x86_64-unix/windowscodecs.so" \
    "${adapter_source}/dlls/x86_64-windows/windowscodecs.dll" \
    "${adapter_source}/dlls/wineserver" \
    "${adapter_source}/pre_run.sh" \
    "${adapter_source}/pre_update.sh" \
    "${adapter_source}/run.sh" \
    "${adapter_source}/wxworkweb.reg" \
    "${adapter_source}/files.7z"; do
    if [[ ! -e "${required_path}" ]]; then
        printf '官方软件包缺少预期文件：%s\n' "${required_path}" >&2
        exit 65
    fi
done
printf '%s  %s\n' "${WECOM_ADAPTER_WININET32_SHA256}" \
    "${adapter_source}/dlls/i386-windows/wininet.dll" | sha256sum --check -
printf '%s  %s\n' "${WECOM_ADAPTER_WININET64_SHA256}" \
    "${adapter_source}/dlls/x86_64-windows/wininet.dll" | sha256sum --check -
printf '%s  %s\n' "${WECOM_ADAPTER_WINESERVER_SHA256}" \
    "${adapter_source}/dlls/wineserver" | sha256sum --check -
if ! grep -Fq "<release version=\"${PACKAGE_VERSION}\" date=\"${PACKAGE_RELEASE_DATE}\">" \
    "${PROJECT_DIR}/flatpak/${APP_ID}.metainfo.xml"; then
    printf 'AppStream 版本与当前打包版本不一致：%s\n' "${PACKAGE_VERSION}" >&2
    exit 65
fi
python3 "${PROJECT_DIR}/scripts/generate-appstream-catalog.py" \
    "${PROJECT_DIR}/flatpak/${APP_ID}.metainfo.xml" "${appstream_catalog}"
printf '%s  %s\n' "${FONT_FILE_SHA256}" "${font_source}" | sha256sum --check -

runtime_dependency_signature="${HELPER_SHA256}:${P7ZIP_SHA256}:${P7ZIP_FULL_SHA256}:${LIBCAPI_SHA256}:${LIBGPHOTO_SHA256}:${LIBGPHOTO_PORT_SHA256}:${LIBPCSCLITE_SHA256}:${LIBSANE_SHA256}:${LIBXML2_SHA256}:${LIBICU74_SHA256}"
project_payload_sha256="$(
    cd "${PROJECT_DIR}"
    { find scripts icons systemd flatpak desktop patches tests -type f -print0 | \
        LC_ALL=C sort -z | xargs -0 sha256sum;
      sha256sum README.md TODO.md PACKAGING.md THIRD_PARTY.md VERSION; } | \
        sha256sum | awk '{print $1}'
)"
WINE10_PORTAL_RICHEDIT64_DLL_SHA256="$(sha256sum "${WINE10_PORTAL_BUILD}/build64/dlls/riched20/x86_64-windows/riched20.dll" | awk '{print $1}')"
WINE10_PORTAL_RICHEDIT32_DLL_SHA256="$(sha256sum "${WINE10_PORTAL_BUILD}/build32/dlls/riched20/i386-windows/riched20.dll" | awk '{print $1}')"
WINE10_PORTAL_OLE64_DLL_SHA256="$(sha256sum "${WINE10_PORTAL_BUILD}/build64/dlls/ole32/x86_64-windows/ole32.dll" | awk '{print $1}')"
WINE10_PORTAL_OLE32_DLL_SHA256="$(sha256sum "${WINE10_PORTAL_BUILD}/build32/dlls/ole32/i386-windows/ole32.dll" | awk '{print $1}')"
build_signature="${APP_ID}:${ENGINE_SHA256}:${PORTAL_WINE_BINARY_SHA256}:${PORTAL_COMDLG64_DLL_SHA256}:${PORTAL_COMDLG64_SO_SHA256}:${PORTAL_COMDLG32_DLL_SHA256}:${PORTAL_COMDLG32_SO_SHA256}:${PORTAL_EXPLORER64_SHA256}:${PORTAL_EXPLORER32_SHA256}:${WINE10_PORTAL_COMDLG64_DLL_SHA256}:${WINE10_PORTAL_COMDLG64_SO_SHA256}:${WINE10_PORTAL_COMDLG32_DLL_SHA256}:${WINE10_PORTAL_RICHEDIT64_DLL_SHA256}:${WINE10_PORTAL_RICHEDIT32_DLL_SHA256}:${WINE10_PORTAL_OLE64_DLL_SHA256}:${WINE10_PORTAL_OLE32_DLL_SHA256}:${WECOM_ADAPTER_SHA256}:${WECOM_ADAPTER_WININET32_SHA256}:${WECOM_ADAPTER_WININET64_SHA256}:${WECOM_ADAPTER_WINESERVER_SHA256}:${FONT_PACKAGE_SHA256}:${EMOJI_FONT_SHA256}:${EMOJI_FONT_LICENSE_SHA256}:${runtime_dependency_signature}:${project_payload_sha256}:normal-mode-v35-wine10-ole-dib"
if [[ -f "${APP_DIR}/metadata" ]] && \
   { [[ ! -f "${BUILD_ROOT}/signature" ]] || \
     [[ "$(<"${BUILD_ROOT}/signature")" != "${build_signature}" ]]; }; then
    preserved_appdir="${APP_DIR}.previous.$(date +%Y%m%d%H%M%S)"
    mv "${APP_DIR}" "${preserved_appdir}"
    printf '已保留旧 appdir：%s\n' "${preserved_appdir}"
fi

if [[ ! -f "${APP_DIR}/metadata" ]]; then
    flatpak build-init --arch=x86_64 \
        "${APP_DIR}" "${APP_ID}" \
        org.freedesktop.Sdk org.freedesktop.Platform "${RUNTIME_VERSION}"
fi

# flatpak build exposes pre-existing application directories as writable but
# keeps runtime-owned parent directories read-only.  Declare every private
# subtree outside the sandbox so clean builds do not depend on an old appdir.
install -d \
    "${APP_DIR}/files/deepin-wine10-stable" \
    "${APP_DIR}/files/lib/deepin-compat" \
    "${APP_DIR}/files/lib/p7zip" \
    "${APP_DIR}/files/share/doc/deepin-wine10-stable" \
    "${APP_DIR}/files/share/doc/deepin-wine-helper" \
    "${APP_DIR}/files/share/doc/fonts-wqy-microhei" \
    "${APP_DIR}/files/share/doc/noto-emoji" \
    "${APP_DIR}/files/share/fonts/truetype/wqy" \
    "${APP_DIR}/files/share/fonts/truetype/noto" \
    "${APP_DIR}/files/share/wecom-deepin"

flatpak build \
    --bind-mount="/run/portal-wine=${PORTAL_WINE_FILES}" \
    --bind-mount="/run/portal-dialog-build=${PORTAL_DIALOG_BUILD}" \
    --bind-mount="/run/wine10-portal-build=${WINE10_PORTAL_BUILD}" \
    --bind-mount="/run/deepin-engine=${engine_source}" \
    --bind-mount="/run/deepin-helper=${helper_source}" \
    --bind-mount="/run/deepin-runtime=${runtime_extract}" \
    --bind-mount="/run/wecom-adapter=${adapter_source}" \
    --bind-mount="/run/deepin-font=${font_source}" \
    --bind-mount="/run/emoji-font=${EMOJI_FONT_FILE}" \
    --bind-mount="/run/emoji-font-license=${EMOJI_FONT_LICENSE_FILE}" \
    --bind-mount="/run/appstream-catalog=${appstream_catalog}" \
    --bind-mount="/run/project=${PROJECT_DIR}" \
    "${APP_DIR}" env LC_ALL=C LANG=C bash -lc '
        set -Eeuo pipefail
        # Start with the complete, previously validated Wine 11 application
        # runtime. This includes both WoW64 halves and winebrowser.exe. Skip
        # the empty i386 extension mount points so a repeated build can update
        # an already-finished appdir without writing through read-only mounts.
        while IFS= read -r -d "" runtime_path; do
            cp -a "${runtime_path}" /app/
        done < <(find /run/portal-wine -mindepth 1 -maxdepth 1 \
            ! -name lib ! -name .ref -print0)
        install -d /app/lib
        while IFS= read -r -d "" runtime_path; do
            cp -a "${runtime_path}" /app/lib/
        done < <(find /run/portal-wine/lib -mindepth 1 -maxdepth 1 \
            ! -name i386-linux-gnu -print0)
        # Keep Wine 11 available for the portal-specific helper paths, but run
        # WeCom itself with the complete ABI-matched Deepin Wine 10 engine.
        # The official adapter window stack cannot be mixed into Wine 11: its
        # Unix user-driver ABI is older and fails during desktop creation.
        cp -a /run/deepin-engine/. /app/deepin-wine10-stable/
        # The retained Wine 11.0 runtime predates the local FileChooser patch.
        # Overlay its matching PE/Unix comdlg32 pairs from the verified portal
        # build; both 32-bit and 64-bit modules are required by WeCom.
        install -m 0644 \
            /run/portal-dialog-build/build64/dlls/comdlg32/x86_64-windows/comdlg32.dll \
            /app/lib/wine/x86_64-windows/comdlg32.dll
        install -m 0755 \
            /run/portal-dialog-build/build64/dlls/comdlg32/comdlg32.so \
            /app/lib/wine/x86_64-unix/comdlg32.so
        install -m 0644 \
            /run/portal-dialog-build/build32/dlls/comdlg32/i386-windows/comdlg32.dll \
            /app/lib/wine/i386-windows/comdlg32.dll
        install -m 0755 \
            /run/portal-dialog-build/build32/dlls/comdlg32/comdlg32.so \
            /app/lib/wine/i386-unix/comdlg32.so
        # Keep Wine 11 Explorer intact except for /select requests. The
        # patched PE files hand those requests to wecom-host-open while all
        # desktop and ordinary Explorer behavior remains upstream Wine.
        install -m 0644 \
            /run/portal-dialog-build/build64/programs/explorer/x86_64-windows/explorer.exe \
            /app/lib/wine/x86_64-windows/explorer.exe
        install -m 0644 \
            /run/portal-dialog-build/build32/programs/explorer/i386-windows/explorer.exe \
            /app/lib/wine/i386-windows/explorer.exe
        # The Wine loader searches its compiled-in DLL directory before
        # WINEDLLPATH. Replace only the verified WinINet PE files from the
        # official WeCom adapter; do not mix its Wine 10 ntdll, kernelbase,
        # user32 or graphics modules into the Wine 11 runtime.
        install -m 0644 \
            /run/wecom-adapter/dlls/i386-windows/wininet.dll \
            /app/lib/wine/i386-windows/wininet.dll
        install -m 0644 \
            /run/wecom-adapter/dlls/x86_64-windows/wininet.dll \
            /app/lib/wine/x86_64-windows/wininet.dll
        install -d /app/bin \
            /app/share/wecom-deepin/adapter \
            /app/share/wecom-deepin/helper/gl-wine \
            /app/share/doc/deepin-wine10-stable \
            /app/share/doc/deepin-wine-helper \
            /app/share/doc/fonts-wqy-microhei \
            /app/share/doc/noto-emoji \
            /app/lib/deepin-compat /app/lib/p7zip \
            /app/share/fonts/truetype/wqy /app/share/fonts/truetype/noto \
            /app/share/applications /app/share/metainfo \
            /app/share/app-info/xmls /app/share/app-info/icons/flatpak/256x256 \
            /app/share/icons/hicolor/256x256/apps
        # Preserve the complete Deepin application package, including its
        # 5.0.7.6005 prefix template, WINEPREDLL overlay, registry and
        # pre-run/update helpers. Do not overlay a newer Tencent installer:
        # the client and compatibility modules are shipped as a matched set.
        cp -a /run/wecom-adapter/. /app/share/wecom-deepin/adapter/
        # WINEPREDLL gives the application adapter priority over the engine.
        # Overlay the Wine 10 PE modules there as well as the matching PE/Unix
        # pairs in the Deepin Wine 10 engine. Never load the Wine 11 comdlg32
        # pair in the enterprise WeCom process.
        install -m 0644 \
            /run/wine10-portal-build/build64/dlls/comdlg32/x86_64-windows/comdlg32.dll \
            /app/deepin-wine10-stable/lib/wine/x86_64-windows/comdlg32.dll
        install -m 0755 \
            /run/wine10-portal-build/build64/dlls/comdlg32/comdlg32.so \
            /app/deepin-wine10-stable/lib/wine/x86_64-unix/comdlg32.so
        install -m 0644 \
            /run/wine10-portal-build/build32/dlls/comdlg32/i386-windows/comdlg32.dll \
            /app/deepin-wine10-stable/lib/wine/i386-windows/comdlg32.dll
        install -m 0644 \
            /run/wine10-portal-build/build64/dlls/riched20/x86_64-windows/riched20.dll \
            /app/deepin-wine10-stable/lib/wine/x86_64-windows/riched20.dll
        install -m 0644 \
            /run/wine10-portal-build/build32/dlls/riched20/i386-windows/riched20.dll \
            /app/deepin-wine10-stable/lib/wine/i386-windows/riched20.dll
        install -m 0644 \
            /run/wine10-portal-build/build64/dlls/comdlg32/x86_64-windows/comdlg32.dll \
            /app/share/wecom-deepin/adapter/dlls/x86_64-windows/comdlg32.dll
        install -m 0644 \
            /run/wine10-portal-build/build32/dlls/comdlg32/i386-windows/comdlg32.dll \
            /app/share/wecom-deepin/adapter/dlls/i386-windows/comdlg32.dll
        install -m 0644 \
            /run/wine10-portal-build/build64/dlls/riched20/x86_64-windows/riched20.dll \
            /app/share/wecom-deepin/adapter/dlls/x86_64-windows/riched20.dll
        install -m 0644 \
            /run/wine10-portal-build/build32/dlls/riched20/i386-windows/riched20.dll \
            /app/share/wecom-deepin/adapter/dlls/i386-windows/riched20.dll
        for arch in x86_64 i386; do
            build_arch=build64
            [[ "${arch}" != i386 ]] || build_arch=build32
            install -m 0644 \
                "/run/wine10-portal-build/${build_arch}/dlls/shell32/${arch}-windows/shell32.dll" \
                "/app/deepin-wine10-stable/lib/wine/${arch}-windows/shell32.dll"
            for dll_root in /app/deepin-wine10-stable/lib/wine \
                /app/share/wecom-deepin/adapter/dlls; do
                install -m 0644 \
                    "/run/wine10-portal-build/${build_arch}/dlls/ole32/${arch}-windows/ole32.dll" \
                    "${dll_root}/${arch}-windows/ole32.dll"
                install -m 0755 \
                    "/run/wine10-portal-build/${build_arch}/programs/explorer/${arch}-windows/explorer.exe" \
                    "${dll_root}/${arch}-windows/explorer.exe"
            done
        done
        # deepin11 adds an application-specific wineserver to WINEPREDLL.  It
        # resolves l_intl.nls relative to its executable, so running it from
        # the adapter/dlls directory makes startup fail inside Flatpak.  Keep
        # the custom server, but install it into the matching engine bin path
        # beside the engine share/wine/nls data and remove the misplaced copy.
        install -m 0755 \
            /app/share/wecom-deepin/adapter/dlls/wineserver \
            /app/deepin-wine10-stable/bin/wineserver
        rm -f /app/share/wecom-deepin/adapter/dlls/wineserver
        # Keep only the helper components used by the normal application
        # startup path.  The Deepin-only DTK updater/banner/uninstaller are
        # intentionally excluded because they are not usable in Flatpak.
        cp -a /run/deepin-helper/gl-wine/. \
            /app/share/wecom-deepin/helper/gl-wine/
        cp -a /run/deepin-runtime/usr/lib/p7zip/. /app/lib/p7zip/
        for command_name in 7z 7za 7zr; do
            ln -sfn "../lib/p7zip/${command_name}" "/app/bin/${command_name}"
        done
        runtime_lib=/run/deepin-runtime/usr/lib/x86_64-linux-gnu
        for library_pattern in \
            "libcapi20.so.3*" \
            "libgphoto2.so.6*" \
            "libgphoto2_port.so.12*" \
            "libpcsclite.so.1" \
            "libpcsclite_real.so.1" \
            "libsane.so.1*" \
            "libxml2.so.2*" \
            "libicuuc.so.74*" \
            "libicudata.so.74*"; do
            cp -a ${runtime_lib}/${library_pattern} /app/lib/deepin-compat/
        done
        install -m 0644 /run/deepin-font \
            /app/share/fonts/truetype/wqy/wqy-microhei.ttc
        install -m 0644 /run/emoji-font \
            /app/share/fonts/truetype/noto/NotoEmoji-wght.ttf
        install -m 0644 /run/emoji-font-license \
            /app/share/doc/noto-emoji/OFL.txt
        install -m 0755 /run/project/scripts/deepin-wine-wrapper.sh \
            /app/bin/deepin-wine
        install -m 0755 /run/project/scripts/initialize-deepin-prefix.sh \
            /app/share/wecom-deepin/initialize-prefix.sh
        install -m 0755 /run/project/scripts/migrate-deepin-prefix-to-wine11.sh \
            /app/share/wecom-deepin/migrate-prefix-to-wine11.sh
        install -m 0755 /run/project/scripts/migrate-deepin-prefix-to-wine10.sh \
            /app/share/wecom-deepin/migrate-prefix-to-wine10.sh
        install -m 0755 /run/project/scripts/configure-emoji-font.sh \
            /app/share/wecom-deepin/configure-emoji-font.sh
        install -m 0755 /run/project/scripts/configure-host-file-open.sh \
            /app/share/wecom-deepin/configure-host-file-open.sh
        install -m 0755 /run/project/scripts/wecom-host-open.sh \
            /app/bin/wecom-host-open
        install -m 0755 /run/project/scripts/patch-wecom-cef.sh \
            /app/share/wecom-deepin/patch-wecom-cef.sh
        install -m 0755 /run/project/scripts/prepare-deepin-runtime.sh \
            /app/share/wecom-deepin/prepare-runtime.sh
        install -m 0755 /run/project/scripts/run-deepin-package.sh \
            /app/bin/wecom-deepin
        install -m 0644 /run/project/scripts/wecom-proxy-environment.sh \
            /app/bin/wecom-proxy-environment.sh
        install -m 0644 /run/project/desktop/io.github.loveyu.WeComWine.Deepin.desktop \
            /app/share/applications/io.github.loveyu.WeComWine.Deepin.desktop
        install -m 0644 /run/project/flatpak/io.github.loveyu.WeComWine.Deepin.metainfo.xml \
            /app/share/metainfo/io.github.loveyu.WeComWine.Deepin.metainfo.xml
        install -m 0644 /run/appstream-catalog \
            /app/share/app-info/xmls/io.github.loveyu.WeComWine.Deepin.xml.gz
        install -m 0644 /run/project/icons/hicolor/256x256/apps/io.github.loveyu.WeComWine.png \
            /app/share/icons/hicolor/256x256/apps/io.github.loveyu.WeComWine.Deepin.png
        install -m 0644 /run/project/icons/hicolor/256x256/apps/io.github.loveyu.WeComWine.png \
            /app/share/app-info/icons/flatpak/256x256/io.github.loveyu.WeComWine.Deepin.png
        # Prevent both explicit and automatic Wine debugger startup.  This is
        # a deliberate product-safety boundary for the WeCom account.
        rm -f /app/bin/winedbg /app/bin/winegdb \
            /app/lib/wine/i386-windows/winedbg.exe \
            /app/lib/wine/x86_64-windows/winedbg.exe \
            /app/deepin-wine10-stable/bin/winedbg \
            /app/deepin-wine10-stable/bin/winegdb \
            /app/deepin-wine10-stable/lib/wine/i386-windows/winedbg.exe \
            /app/deepin-wine10-stable/lib/wine/x86_64-windows/winedbg.exe
    '

copyright_file="${engine_extract}/usr/share/doc/deepin-wine10-stable/copyright"
if [[ -f "${copyright_file}" ]]; then
    flatpak build --bind-mount="/run/deepin-copyright=${copyright_file}" \
        "${APP_DIR}" install -m 0644 /run/deepin-copyright \
        /app/share/doc/deepin-wine10-stable/copyright
fi

font_copyright_file="${font_extract}/usr/share/doc/fonts-wqy-microhei/copyright"
if [[ -f "${font_copyright_file}" ]]; then
    flatpak build --bind-mount="/run/font-copyright=${font_copyright_file}" \
        "${APP_DIR}" install -m 0644 /run/font-copyright \
        /app/share/doc/fonts-wqy-microhei/copyright
fi

# Compat.i386 and GL32 need a real parent directory in the committed /app.
# Flatpak cannot synthesize it later because the application tree is read-only.
install -d "${APP_DIR}/files/lib/i386-linux-gnu"
"${SCRIPT_DIR}/bundle-host-integration.sh" "${APP_DIR}"

if [[ ! -f "${BUILD_ROOT}/finished" ]] || \
   [[ "$(<"${BUILD_ROOT}/finished")" != "${build_signature}" ]]; then
    gl_merge_dirs='vulkan/icd.d;glvnd/egl_vendor.d;egl/egl_external_platform.d;OpenCL/vendors;lib/dri;lib/d3d;lib/gbm;vulkan/explicit_layer.d;vulkan/implicit_layer.d;vdpau'
    flatpak build-finish \
        --command=wecom-deepin \
        --share=ipc \
        --share=network \
        --talk-name=org.freedesktop.FileManager1 \
        --talk-name=org.freedesktop.Flatpak \
        --socket=x11 \
        --socket=pulseaudio \
        --device=dri \
        --allow=multiarch \
        --filesystem=home \
        --extension=org.freedesktop.Platform.Compat.i386=directory=lib/i386-linux-gnu \
        --extension=org.freedesktop.Platform.Compat.i386=version=25.08 \
        --extension=org.freedesktop.Platform.GL32=directory=lib/i386-linux-gnu/GL \
        --extension=org.freedesktop.Platform.GL32=version=1.4 \
        '--extension=org.freedesktop.Platform.GL32=versions=25.08;25.08-extra;1.4' \
        --extension=org.freedesktop.Platform.GL32=subdirectories=true \
        --extension=org.freedesktop.Platform.GL32=no-autodownload=true \
        --extension=org.freedesktop.Platform.GL32=download-if=active-gl-driver \
        --extension=org.freedesktop.Platform.GL32=enable-if=active-gl-driver \
        --extension=org.freedesktop.Platform.GL32=autoprune-unless=active-gl-driver \
        --extension="org.freedesktop.Platform.GL32=merge-dirs=${gl_merge_dirs}" \
        --extension=org.freedesktop.Platform.codecs_extra.i386=directory=lib/i386-linux-gnu/codecs-extra \
        --extension=org.freedesktop.Platform.codecs_extra.i386=version=25.08-extra \
        --env=WINEPREFIX=/var/data/wine-wecom-deepin \
        --env=LANG=zh_CN.UTF-8 \
        --env=LC_ALL=zh_CN.UTF-8 \
        --env=XMODIFIERS=@im=fcitx \
        --env=GTK_IM_MODULE=fcitx \
        --env=QT_IM_MODULE=fcitx \
        --env=ATTACH_FILE_DIALOG=1 \
        --env=WINE_FORCE_PORTAL=1 \
        --env=PATH=/app/bin:/usr/bin \
        --env=LD_LIBRARY_PATH=/app/lib/deepin-compat:/app/lib \
        --env=WINEDLLPATH=/app/lib/wine \
        --env=WINE_WMCLASS=com.qq.weixin.work.deepin \
        "${APP_DIR}"
    printf '%s\n' "${build_signature}" > "${BUILD_ROOT}/finished"
fi
printf '%s\n' "${build_signature}" > "${BUILD_ROOT}/signature"

# Export the shared engine and thin a copy, preserving the full appdir for incremental builds.
SHARED_WINE_SOURCE_FILES="${APP_DIR}/files" \
SHARED_WINE_SOURCE_SIGNATURE="${build_signature}" \
SHARED_WINE_SKIP_INSTALL="${SKIP_INSTALL}" \
    "${SCRIPT_DIR}/build-shared-wine-runtime.sh"
shared_cache="${SHARED_WINE_CACHE_DIR:-${XDG_CACHE_HOME}/shared-wine-flatpak}"
shared_runtime_build="$(<"${shared_cache}/latest-build")"
export_app_dir="$(mktemp -d "${BUILD_ROOT}/shared-appdir.XXXXXX")"
cp -a --reflink=auto "${APP_DIR}/files" "${export_app_dir}/files"
cp -a "${APP_DIR}/metadata" "${export_app_dir}/metadata"
"${SCRIPT_DIR}/use-shared-wine-runtime.sh" \
    "${export_app_dir}" "${shared_runtime_build}/files"
flatpak build-finish "${export_app_dir}"

flatpak build-export --disable-fsync --update-appstream \
    --subject="WeCom ${PACKAGE_VERSION} with Deepin Wine ${ENGINE_VERSION}" \
    "${LOCAL_REPO}" "${export_app_dir}" "${APP_BRANCH}"

repo_url="file://${LOCAL_REPO}"
if flatpak remotes --user --columns=name | grep -Fxq "${REMOTE_NAME}"; then
    flatpak remote-modify --user --url="${repo_url}" "${REMOTE_NAME}"
else
    flatpak remote-add --user --no-gpg-verify "${REMOTE_NAME}" "${repo_url}"
fi

if [[ "${SKIP_INSTALL}" != "1" ]]; then
    flatpak install --user --noninteractive -y --reinstall --no-deps --no-related \
        "${REMOTE_NAME}" "${APP_ID}//${APP_BRANCH}"
fi

flatpak build-bundle --runtime-repo=https://dl.flathub.org/repo/flathub.flatpakrepo \
    "${LOCAL_REPO}" "${BUNDLE_FILE}" "${APP_ID}" "${APP_BRANCH}"
sha256sum "${BUNDLE_FILE}" > "${BUNDLE_FILE}.sha256"

source "${PROJECT_DIR}/flatpak/shared-wine.conf"
shared_repo="${SHARED_WINE_REPO:-${XDG_DATA_HOME}/shared-wine-flatpak/repo}"
shared_bundle="${ARTIFACT_DIR}/${SHARED_WINE_ID}-${SHARED_WINE_BRANCH}-x86_64.flatpak"
flatpak build-bundle --runtime "${shared_repo}" "${shared_bundle}" \
    "${SHARED_WINE_ID}" "${SHARED_WINE_BRANCH}"
sha256sum "${shared_bundle}" > "${shared_bundle}.sha256"

if [[ "${SKIP_INSTALL}" == "1" ]]; then
    printf '已创建（未安装）：%s//%s\n' "${APP_ID}" "${APP_BRANCH}"
else
    printf '已创建并安装：%s//%s\n' "${APP_ID}" "${APP_BRANCH}"
fi
printf '本地私有 Flatpak：%s\n' "${BUNDLE_FILE}"
printf '注意：该制品含官方 Deepin/企业微信适配二进制，不得作为本项目公开附件发布。\n'
