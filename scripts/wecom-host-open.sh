#!/usr/bin/env bash

set -Eeuo pipefail

target="${1:-}"
if [[ -z "${target}" ]]; then
    exit 64
fi

gdbus_command="${WECOM_GDBUS_COMMAND:-gdbus}"
xdg_open_command="${WECOM_XDG_OPEN_COMMAND:-xdg-open}"
getfattr_command="${WECOM_GETFATTR_COMMAND:-getfattr}"
python_command="${WECOM_PYTHON_COMMAND:-python3}"

resolve_wecom_select() {
    "${python_command}" - "$1" "${getfattr_command}" <<'PY'
import os
import pathlib
import re
import subprocess
import sys
import urllib.parse

target = sys.argv[1]
getfattr_command = sys.argv[2]

def resolve_portal_path(posix_path: str) -> str | None:
    match = re.match(r"^(/run/user/[0-9]+/doc/[^/]+|/run/flatpak/doc/[^/]+)/(.*)$", posix_path)
    if not match:
        return None
    portal_root, portal_rel = match.group(1), match.group(2)
    if not portal_rel:
        return None
    host_root = os.environ.get("WECOM_DOCUMENT_PORTAL_HOST_PATH", "")
    if not host_root:
        try:
            raw = os.getxattr(portal_root, "user.document-portal.host-path")
            host_root = raw.rstrip(b"\x00").decode("utf-8", errors="surrogateescape")
        except OSError:
            proc = subprocess.run(
                [getfattr_command, "--only-values", "-n", "user.document-portal.host-path", portal_root],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                check=False,
            )
            if proc.returncode != 0:
                return None
            host_root = proc.stdout.rstrip(b"\x00\r\n").decode("utf-8", errors="surrogateescape")
    if not host_root.startswith("/"):
        return None
    host_root_norm = os.path.normpath(host_root)
    combined = os.path.normpath(os.path.join(host_root_norm, portal_rel.lstrip("/")))
    if combined != host_root_norm and not combined.startswith(host_root_norm.rstrip("/") + "/"):
        return None
    return combined

if re.match(r"^wecom-select:file:///[Cc]:/", target):
    flatpak_id = os.environ.get("FLATPAK_ID", "")
    wineprefix = os.environ.get("WINEPREFIX", "")
    home = os.environ.get("HOME", "")
    if not flatpak_id or not home or not wineprefix.startswith("/var/data/"):
        sys.stderr.write(f"无法映射 Flatpak Wine C: 路径：{target}\n")
        sys.exit(65)
    raw_rel = urllib.parse.unquote(urllib.parse.urlsplit(target[len("wecom-select:"):]).path)
    # raw_rel 形如 /C:/users/...
    rel_after_drive = raw_rel[3:].lstrip("/")
    host_prefix = os.path.normpath(os.path.join(home, ".var", "app", flatpak_id, "data", wineprefix[len("/var/data/"):]))
    drive_c = os.path.normpath(os.path.join(host_prefix, "drive_c"))
    resolved = os.path.normpath(os.path.join(drive_c, rel_after_drive))
    if resolved != drive_c and not resolved.startswith(drive_c + "/"):
        sys.stderr.write(f"拒绝越界的 Wine C: 路径：{target}\n")
        sys.exit(65)
elif re.match(r"^wecom-select:file:///[Zz]:/", target):
    raw_path = urllib.parse.unquote(urllib.parse.urlsplit(target[len("wecom-select:"):]).path)
    posix_path = os.path.normpath("/" + raw_path[3:].lstrip("/"))
    portal_resolved = resolve_portal_path(posix_path)
    resolved = portal_resolved if portal_resolved is not None else posix_path
else:
    sys.stderr.write(f"不支持的 Wine Explorer 选择 URI：{target}\n")
    sys.exit(65)

item_path = pathlib.Path(resolved)
parent_path = item_path.parent if str(item_path) != "/" else pathlib.Path("/")
print(item_path.as_uri())
print(parent_path.as_uri())
PY
}

case "${target}" in
    wecom-select:*)
        mapfile -t resolved_uris < <(resolve_wecom_select "${target}")
        if (( ${#resolved_uris[@]} < 2 )); then
            exit 65
        fi
        uri="${resolved_uris[0]}"
        parent_uri="${resolved_uris[1]}"
        ;;
    -*)
        printf '拒绝以连字符开头的打开目标：%s\n' "${target}" >&2
        exit 64
        ;;
    *)
        exec "${xdg_open_command}" "${target}"
        ;;
esac

escaped_uri="${uri//\\/\\\\}"
escaped_uri="${escaped_uri//\'/\\\'}"
if "${gdbus_command}" call --session \
    --dest org.freedesktop.FileManager1 \
    --object-path /org/freedesktop/FileManager1 \
    --method org.freedesktop.FileManager1.ShowItems \
    "['${escaped_uri}']" '' >/dev/null; then
    exit 0
fi

# FileManager1 is optional. Opening the containing directory through OpenURI
# is still preferable to falling back to Wine Explorer.
exec "${xdg_open_command}" "${parent_uri}"
