SHELL := bash
.SHELLFLAGS := -eu -o pipefail -c

REPO := $(CURDIR)
PACKAGE_NAME := grokbot-linux
PACKAGE_WITH_UPDATER ?= 1
RPM_GLOB := $(REPO)/dist/$(PACKAGE_NAME)-*.rpm
TARBALL_GLOB := $(REPO)/dist/Grok_Bot_*_linux_x64.tar.gz
.DEFAULT_GOAL := help

define detect_package_format
format=""; \
if [ -r /etc/os-release ]; then . /etc/os-release; fi; \
tokens="$${ID:-} $${ID_LIKE:-}"; \
case " $$tokens " in \
  *" fedora "*|*" rhel "*|*" centos "*|*" suse "*|*" opensuse "*) format=rpm ;; \
  *" debian "*|*" ubuntu "*|*" linuxmint "*|*" pop "*) format=tarball ;; \
esac; \
[ -n "$$format" ] || { command -v rpmbuild >/dev/null 2>&1 && format=rpm; }; \
printf '%s\n' "$$format"
endef

.PHONY: help test detect port rpm package install bootstrap-native install-native update-native service-enable service-status check-now

help:
	@printf '\nGrok Bot Linux port\n\n'
	@printf '  %-22s %s\n' 'make bootstrap-native' 'Install build tools, build the RPM, and install it'
	@printf '  %-22s %s\n' 'make install-native' 'Build and install when tools are already present'
	@printf '  %-22s %s\n' 'make update-native' 'Rebuild from the Cursor feed and reinstall'
	@printf '  %-22s %s\n' 'make rpm' 'Build dist/*.rpm from the slimmed tarball'
	@printf '  %-22s %s\n' 'make check-now' 'Run one update-manager feed check'
	@printf '  %-22s %s\n' 'make test' 'Run the unit tests'
	@printf '\nVariables:\n  PACKAGE_WITH_UPDATER=0\n\n'

test:
	bash tests/test-detect-version.sh
	bash tests/test-update-manager.sh

detect:
	bash scripts/detect-version.sh

port:
	bash scripts/port.sh

rpm:
	PACKAGE_WITH_UPDATER="$(PACKAGE_WITH_UPDATER)" bash scripts/rpm.sh

package:
	@format="$$( $(detect_package_format) )"; \
	case "$$format" in \
	  rpm) $(MAKE) rpm PACKAGE_WITH_UPDATER="$(PACKAGE_WITH_UPDATER)" ;; \
	  *) echo 'This checkout builds a Fedora RPM. Use the tarball on other distros, or install rpm-build.' >&2; exit 1 ;; \
	esac

install:
	@latest() { "$(REPO)/scripts/select-latest-package.sh" "$$1"; }; \
	format="$$( $(detect_package_format) )"; \
	case "$$format" in \
	  rpm) \
	    artifact="$${RPM:-$$(latest '$(RPM_GLOB)')}"; \
	    [ -n "$$artifact" ]; \
	    if [ -x /usr/share/grok-bot/grok-bot.bin ]; then \
	      if bash -c 'for p in /proc/[0-9]*; do e=$$(readlink "$$p/exe" 2>/dev/null || true); [ "$$e" = /usr/share/grok-bot/grok-bot.bin ] && exit 0; done; exit 1'; then \
	        echo 'error: close Grok Bot before installing the package' >&2; \
	        exit 1; \
	      fi; \
	    fi; \
	    if command -v dnf >/dev/null 2>&1; then \
	      nevra="$$(rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' "$$artifact")"; \
	      if rpm -q "$$nevra" >/dev/null 2>&1; then \
	        "$(REPO)/scripts/sudo-with-alert.sh" dnf reinstall -y "$$artifact"; \
	      else \
	        "$(REPO)/scripts/sudo-with-alert.sh" dnf install -y "$$artifact"; \
	      fi; \
	    else \
	      "$(REPO)/scripts/sudo-with-alert.sh" rpm -Uvh --force "$$artifact"; \
	    fi ;; \
	  *) echo 'No supported package manager found. Extract the tarball instead.' >&2; exit 1 ;; \
	esac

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
