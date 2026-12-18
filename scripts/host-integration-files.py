#!/usr/bin/env python3

"""记录并卸载本项目安装的文件，保留前缀、状态、缓存和用户自行添加的文件。"""

from __future__ import annotations

import json
import os
from pathlib import Path, PurePosixPath
import subprocess
import sys


DIRECTORIES = ("desktop", "flatpak", "icons", "patches", "scripts", "systemd", "tests")
DOCUMENTS = ("README.md", "TODO.md", "PACKAGING.md", "THIRD_PARTY.md", "VERSION")
HOST_SERVICE = "wecom-flatpak-poc-host-integration.service"
ICON_NAME = "io.github.loveyu.WeComWine.png"
DESKTOP_NAME = "io.github.loveyu.WeComWine.desktop"


def roots() -> dict[str, Path]:
    home = Path.home().resolve()
    data = Path(os.environ.get("XDG_DATA_HOME") or str(home / ".local/share")).resolve()
    config = Path(os.environ.get("XDG_CONFIG_HOME") or str(home / ".config")).resolve()
    raw_install = Path(os.environ.get("WECOM_INSTALL_ROOT") or str(data / "wecom-wine-flatpak"))
    if not raw_install.is_absolute():
        raise ValueError("安装目录必须是独立的绝对路径")
    install = raw_install.resolve()
    if install in (Path("/"), home, data, config):
        raise ValueError("安装目录必须是独立的绝对路径")
    return {"install": install, "data": data, "config": config}


def record(source: Path, locations: dict[str, Path]) -> None:
    entries: set[tuple[str, str]] = set()
    for directory in DIRECTORIES:
        for path in (source / directory).rglob("*"):
            if path.is_file() or path.is_symlink():
                entries.add(("install", path.relative_to(source).as_posix()))
    for name in (*DOCUMENTS, "host-integration.sha256", "bin/inspect-wecom-shadow.exe"):
        if (locations["install"] / name).is_file():
            entries.add(("install", name))
    entries.add(("install", ".flatpak-observed"))
    entries.add(("install", "bin/inspect-wecom-shadow.exe"))

    units = sorted(path.name for path in (source / "systemd").iterdir() if path.is_file())
    for name in units:
        # 源码安装与 Flatpak 首次启动共用同一安装器，也支持自定义安装根目录。
        content = (source / "systemd" / name).read_text()
        prefix = "ExecStart=%h/.local/share/wecom-wine-flatpak/"
        lines = []
        for line in content.splitlines():
            if line.startswith(prefix):
                executable = str(locations["install"] / line[len(prefix):])
                executable = executable.replace("\\", "\\\\").replace('"', '\\"').replace("%", "%%")
                line = f'ExecStart="{executable}"'
            lines.append(line)
        target = locations["config"] / "systemd/user" / name
        target.write_text("\n".join(lines) + "\n")
        entries.add(("config", f"systemd/user/{name}"))

    for path in (source / "icons/hicolor").glob(f"*/apps/{ICON_NAME}"):
        entries.add(("data", path.relative_to(source).as_posix()))
    desktop = locations["data"] / "applications" / DESKTOP_NAME
    if desktop.is_file() and "Exec=systemctl --user start wecom-flatpak-poc.target" in desktop.read_text():
        entries.add(("data", f"applications/{DESKTOP_NAME}"))

    manifest_path = locations["install"] / ".installed-files.json"
    # 升级时清理旧清单中已下线的旧项目文件，保留用户自行新增的文件。
    if manifest_path.is_file():
        try:
            old_manifest = json.loads(manifest_path.read_text())
            if old_manifest.get("version") == 1:
                for old_root, old_rel in old_manifest.get("files", []):
                    if (old_root, old_rel) in entries:
                        continue
                    old_posix = PurePosixPath(old_rel)
                    if old_root == "install" and not old_posix.is_absolute() and ".." not in old_posix.parts:
                        (locations["install"] / old_rel).unlink(missing_ok=True)
        except (OSError, ValueError, TypeError):
            pass

    manifest = {"version": 1, "files": sorted(entries)}
    manifest_tmp = locations["install"] / f".installed-files.json.tmp.{os.getpid()}"
    manifest_tmp.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
    manifest_tmp.replace(manifest_path)


def remove(locations: dict[str, Path]) -> None:
    manifest_path = locations["install"] / ".installed-files.json"
    manifest = json.loads(manifest_path.read_text())
    if manifest.get("version") != 1:
        raise ValueError("不支持的安装文件清单版本")
    files = []
    units = []
    # 先完整校验清单，再停止服务和删除文件；不递归删除任何数据目录。
    for root_name, relative in manifest["files"]:
        path = PurePosixPath(relative)
        if root_name not in locations or path.is_absolute() or ".." in path.parts or relative in ("", "."):
            raise ValueError("安装文件清单包含非法路径")
        if root_name == "config":
            if path.parent != PurePosixPath("systemd/user") or not (
                path.name == "wecom-flatpak-poc.target"
                or (path.name.startswith("wecom-flatpak-poc-") and path.suffix == ".service")
            ):
                raise ValueError("安装文件清单包含非项目 systemd 单元")
            units.append(path.name)
        if root_name == "data" and not (
            relative == f"applications/{DESKTOP_NAME}"
            or (relative.startswith("icons/hicolor/") and path.name == ICON_NAME)
        ):
            raise ValueError("安装文件清单包含非项目桌面资源")
        files.append((root_name, locations[root_name] / relative))

    if os.environ.get("WECOM_SKIP_SYSTEMD_RELOAD") != "1":
        for unit in units:
            command = ["systemctl", "--user", "disable", "--no-reload"]
            # 卸载监视器可以删除自己的文件，退出后由 systemd 回收该单元。
            if unit != HOST_SERVICE or os.environ.get("WECOM_UNINSTALL_FROM_SERVICE") != "1":
                command.append("--now")
            subprocess.run([*command, unit], check=False)

    directories: set[tuple[str, Path]] = set()
    for root_name, path in files:
        path.unlink(missing_ok=True)
        parent = path.parent
        while parent != locations[root_name]:
            directories.add((root_name, parent))
            parent = parent.parent
    manifest_path.unlink()
    for _root_name, directory in sorted(directories, key=lambda item: len(item[1].parts), reverse=True):
        try:
            directory.rmdir()
        except OSError:
            pass  # 共享目录或用户新增文件继续保留。
    try:
        locations["install"].rmdir()
    except OSError:
        pass

    if os.environ.get("WECOM_SKIP_SYSTEMD_RELOAD") != "1":
        subprocess.run(["systemctl", "--user", "daemon-reload"], check=True)
    print("已删除企业微信宿主集成脚本和服务，保留登录前缀、用户数据、缓存及共享 Wine 基础包。")


def main() -> None:
    locations = roots()
    if len(sys.argv) == 3 and sys.argv[1] == "record":
        record(Path(sys.argv[2]), locations)
    elif sys.argv[1:] == ["remove"]:
        remove(locations)
    else:
        raise ValueError("用法：host-integration-files.py record SOURCE | remove")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError) as error:
        print(f"宿主集成文件处理失败：{error}", file=sys.stderr)
        sys.exit(2)
