SHELL := bash
.SHELLFLAGS := -eu -o pipefail -c

REPO := $(CURDIR)
PACKAGE_NAME := grokbot-linux
PACKAGE_WITH_UPDATER ?= 1
RPM_GLOB := $(REPO)/dist/$(PACKAGE_NAME)-*.rpm
DEB_GLOB := $(REPO)/dist/$(PACKAGE_NAME)_*.deb
PKG_GLOB := $(REPO)/dist/$(PACKAGE_NAME)-*.pkg.tar.*
TARBALL_GLOB := $(REPO)/dist/Grok_Bot_*_linux_x64.tar.gz
.DEFAULT_GOAL := help

define host_package_format
bash -c 'source "$(REPO)/scripts/lib/linux-target-detect.sh"; detect_package_format'
endef

.PHONY: help test detect port rpm deb pkg package install bootstrap-native install-native update-native service-enable service-status check-now

help:
	@printf '\nGrok Bot Linux port\n\n'
	@printf '  %-22s %s\n' 'make bootstrap-native' 'Install build tools, build the native package, and install it'
	@printf '  %-22s %s\n' 'make install-native' 'Build and install when tools are already present'
	@printf '  %-22s %s\n' 'make update-native' 'Rebuild from the Cursor feed and reinstall'
	@printf '  %-22s %s\n' 'make rpm' 'Build dist/*.rpm (Fedora/RHEL)'
	@printf '  %-22s %s\n' 'make deb' 'Build dist/*.deb (Debian/Ubuntu)'
	@printf '  %-22s %s\n' 'make pkg' 'Build dist/*.pkg.tar.zst (Arch)'
	@printf '  %-22s %s\n' 'make check-now' 'Run one update-manager feed check'
	@printf '  %-22s %s\n' 'make test' 'Run the unit tests'
	@printf '\nVariables:\n  PACKAGE_WITH_UPDATER=0\n\n'

test:
	bash tests/test-detect-version.sh
	bash tests/test-update-manager.sh
	node --test tests/test-presence-state.js
	bash tests/test-inject-presence.sh

detect:
	bash scripts/detect-version.sh

port:
	bash scripts/port.sh

rpm:
	PACKAGE_WITH_UPDATER="$(PACKAGE_WITH_UPDATER)" bash scripts/rpm.sh

deb:
	PACKAGE_WITH_UPDATER="$(PACKAGE_WITH_UPDATER)" bash scripts/deb.sh

pkg:
	PACKAGE_WITH_UPDATER="$(PACKAGE_WITH_UPDATER)" bash scripts/pkg.sh

package:
	@format="$$( $(host_package_format) )"; \
	case "$$format" in \
	  rpm) $(MAKE) rpm PACKAGE_WITH_UPDATER="$(PACKAGE_WITH_UPDATER)" ;; \
	  deb) $(MAKE) deb PACKAGE_WITH_UPDATER="$(PACKAGE_WITH_UPDATER)" ;; \
	  pacman) $(MAKE) pkg PACKAGE_WITH_UPDATER="$(PACKAGE_WITH_UPDATER)" ;; \
	  *) echo "No native packager for this distro ($$format). Use make port and the tarball." >&2; exit 1 ;; \
	esac

install:
	@latest() { "$(REPO)/scripts/select-latest-package.sh" "$$1"; }; \
	format="$$( $(host_package_format) )"; \
	case "$$format" in \
	  rpm) glob='$(RPM_GLOB)' ;; \
	  deb) glob='$(DEB_GLOB)' ;; \
	  pacman) glob='$(PKG_GLOB)' ;; \
	  *) echo 'No supported package manager found. Extract the tarball instead.' >&2; exit 1 ;; \
	esac; \
	artifact="$${PACKAGE:-$${RPM:-$$(latest "$$glob")}}"; \
	[ -n "$$artifact" ]; \
	if [ -x /usr/share/grok-bot-linux/grok-bot.bin ] || [ -x /usr/share/grok-bot/grok-bot.bin ]; then \
	  if bash -c 'for p in /proc/[0-9]*; do e=$$(readlink "$$p/exe" 2>/dev/null || true); [ "$$e" = /usr/share/grok-bot-linux/grok-bot.bin ] || [ "$$e" = /usr/share/grok-bot/grok-bot.bin ] && exit 0; done; exit 1'; then \
	    echo 'error: quit Grok Bot Linux (File → Quit or Ctrl+Q) before installing the package' >&2; \
	    exit 1; \
	  fi; \
	fi; \
	case "$$artifact" in \
	  /*) ;; \
	  *) artifact="$(REPO)/$$artifact" ;; \
	esac; \
	artifact="$$(readlink -f "$$artifact")"; \
	"$(REPO)/scripts/sudo-with-alert.sh" "$(REPO)/scripts/install-built-package.sh" "$$artifact"

bootstrap-native:
	bash scripts/install-deps.sh
	$(MAKE) install-native

install-native:
	$(MAKE) package
	$(MAKE) install

update-native:
	@if git rev-parse --is-inside-work-tree >/dev/null 2>&1 && git remote get-url origin >/dev/null 2>&1; then \
	  git pull --ff-only; \
	fi
	$(MAKE) install-native

service-enable:
	systemctl --user daemon-reload
	systemctl --user enable --now grokbot-update-manager.service

service-status:
	systemctl --user status grokbot-update-manager.service --no-pager

check-now:
	bash scripts/update-manager.sh check-now
