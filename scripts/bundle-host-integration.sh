#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
PROJECT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"
APP_DIR="${1:?用法：bundle-host-integration.sh APPDIR}"
PAYLOAD="${APP_DIR}/files/share/wecom-host-integration"
rm -rf -- "${PAYLOAD}"
install -d "${PAYLOAD}" "${PAYLOAD}/bin"
for directory in desktop flatpak icons patches scripts systemd tests; do
    cp -a "${PROJECT_DIR}/${directory}" "${PAYLOAD}/"
done
for document in README.md TODO.md PACKAGING.md THIRD_PARTY.md VERSION; do
    install -m 0644 "${PROJECT_DIR}/${document}" "${PAYLOAD}/"
done
chmod +x "${PAYLOAD}"/scripts/*.sh
i686-w64-mingw32-gcc -O2 -s -Wall -Wextra -Werror -Wl,--no-insert-timestamp \
    "${PROJECT_DIR}/scripts/inspect-wecom-shadow.c" \
    -o "${PAYLOAD}/bin/inspect-wecom-shadow.exe" -luser32
(
    cd "${PAYLOAD}"
    find desktop flatpak icons patches scripts systemd tests bin \
        -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum
    sha256sum README.md TODO.md PACKAGING.md THIRD_PARTY.md VERSION
) > "${PAYLOAD}/host-integration.sha256"
