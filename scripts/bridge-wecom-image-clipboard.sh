#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
source "${SCRIPT_DIR}/common.sh"
load_desktop_environment
exec 8> "${XDG_RUNTIME_DIR:-${STATE_DIR}}/wecom-image-clipboard.lock"
flock -n 8 || exit 0

STATUS_FILE="${STATE_DIR}/image-clipboard-bridge.status"

for command_name in python3 magick; do
    if ! command -v "${command_name}" >/dev/null 2>&1; then
        write_status "${STATUS_FILE}" "unavailable" "missing=${command_name}"
        printf '%s image clipboard bridge unavailable: missing=%s\n' \
            "$(date --iso-8601=seconds)" "${command_name}"
        exit 0
    fi
done

if [[ -z "${WAYLAND_DISPLAY:-}" || ! -x "$(command -v wl-paste 2>/dev/null || true)" ]] && \
   ! command -v copyq >/dev/null 2>&1; then
    write_status "${STATUS_FILE}" "unavailable" "missing=wl-paste|copyq"
    printf '%s image clipboard bridge unavailable: missing=wl-paste|copyq\n' \
        "$(date --iso-8601=seconds)"
    exit 0
fi

umask 077
exec python3 "${SCRIPT_DIR}/bridge-wecom-image-clipboard.py" "$@"
