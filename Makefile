SHELL := /bin/bash

PROJECT := wecom-wine-flatpak
VERSION := $(shell tr -d '[:space:]' < VERSION)
DIST_DIR ?= dist
SOURCE_DATE_EPOCH ?= 0
ARCHIVE := $(DIST_DIR)/$(PROJECT)-$(VERSION).tar.gz

.PHONY: all check install-user uninstall-user flatpak-bundles shared-wine-runtime shared-wecom-app deepin-wine10-portal deepin-flatpak-local publish-lan dist clean

all: check

check:
	@for script in scripts/*.sh; do bash -n "$$script" || exit; done
	@bash -n scripts/install-release.sh.in
	@bash tests/wecom-host-open.sh
	@bash tests/wecom-proxy-environment.sh
	@bash tests/emoji-font-configuration.sh
	@bash tests/deepin-first-launch.sh
	@bash tests/deepin-bootstrap.sh
	@bash tests/deepin-portal-isolation.sh
	@bash tests/shared-wine-runtime.sh
	@bash tests/wecom-window-integration.sh
	@bash tests/wecom-shadow-cleanup.sh
	@bash tests/wecom-tray-container.sh
	@bash tests/wecom-image-clipboard-bridge.sh
	@bash tests/install-user-integration.sh
	@bash tests/host-integration-lifecycle.sh
	@if command -v appstreamcli >/dev/null 2>&1; then \
		appstreamcli validate --no-net flatpak/io.github.loveyu.WeComWine.Deepin.metainfo.xml; \
	fi
	@set -euo pipefail; \
	tmp_catalog="$$(mktemp --suffix=.xml.gz)"; \
	trap 'rm -f -- "$$tmp_catalog"' EXIT; \
	python3 scripts/generate-appstream-catalog.py \
		flatpak/io.github.loveyu.WeComWine.Deepin.metainfo.xml "$$tmp_catalog"; \
	if command -v appstreamcli >/dev/null 2>&1; then \
		appstreamcli validate --no-net "$$tmp_catalog"; \
	fi
	@if command -v i686-w64-mingw32-gcc >/dev/null 2>&1; then \
		set -euo pipefail; \
		tmp_dir="$$(mktemp -d)"; \
		trap 'rm -rf -- "$$tmp_dir"' EXIT; \
		i686-w64-mingw32-gcc -municode -O2 -Wall -o "$$tmp_dir/clipboard-smoke.exe" tests/clipboard-smoke.c -lole32 -lgdi32; \
		i686-w64-mingw32-gcc -municode -O2 -Wall -o "$$tmp_dir/richedit-image-paste-smoke.exe" tests/richedit-image-paste-smoke.c -lole32 -lgdi32 -luuid; \
		i686-w64-mingw32-gcc -O2 -Wall -o "$$tmp_dir/inspect-wecom-shadow.exe" scripts/inspect-wecom-shadow.c -luser32; \
	fi
	@python3 -c 'from pathlib import Path; [compile(path.read_text(), str(path), "exec") for path in Path("scripts").glob("*.py")]'
	@test "$$(find patches/wine-portal -maxdepth 1 -type f -name '*.patch' | wc -l)" -eq 17
	@test "$$(find patches/wine10-portal -maxdepth 1 -type f -name '*.patch' | wc -l)" -eq 5
	@if git rev-parse --is-inside-work-tree >/dev/null 2>&1 && \
		git ls-files | grep -Eiq '\.(7z|deb|exe|msi|dll|ttf|ttc|otf|bundle|flatpak)$$'; then \
		echo '错误：仓库中不能包含安装包或二进制发行制品' >&2; exit 1; \
	fi
	@if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then git diff --check; fi

install-user: check
	@./scripts/install-user.sh

uninstall-user:
	@bash scripts/uninstall-user.sh

flatpak-bundles: check
	@./scripts/package-flatpaks.sh

deepin-wine10-portal: check
	@./scripts/build-deepin-wine10-portal.sh

shared-wine-runtime: check
	@./scripts/build-shared-wine-runtime.sh

shared-wecom-app: check
	@./scripts/build-shared-wecom-app.sh

publish-lan: check
	@bash scripts/publish-lan-repo.sh

deepin-flatpak-local: check
	@./scripts/build-deepin-wine-flatpak.sh

dist: check
	@mkdir -p "$(DIST_DIR)"
	@set -o pipefail; tar \
		--exclude='./.git' \
		--exclude='./dist' \
		--exclude='./artifacts' \
		--exclude='./logs' \
		--sort=name \
		--mtime="@$(SOURCE_DATE_EPOCH)" \
		--owner=0 --group=0 --numeric-owner \
		--transform="s,^\.$$,$(PROJECT)-$(VERSION)," \
		--transform="s,^\./,$(PROJECT)-$(VERSION)/," \
		-cf - . | gzip -n > "$(ARCHIVE)"
	@sha256sum "$(ARCHIVE)" > "$(ARCHIVE).sha256"
	@printf '已生成 %s\n' "$(ARCHIVE)"

clean:
	@find "$(DIST_DIR)" -maxdepth 1 -type f \
		\( -name '$(PROJECT)-*.tar.gz' -o -name '$(PROJECT)-*.tar.gz.sha256' \) \
		-delete 2>/dev/null || true
