#!/bin/bash
# Install build and package tools for grokbot-linux.
set -Eeuo pipefail
unset CDPATH

SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/linux-target-detect.sh"

run_privileged() {
  if [ "$(id -u)" -eq 0 ]; then
    "$@"
  else
    "$SCRIPT_DIR/sudo-with-alert.sh" "$@"
  fi
}

info() { printf '[deps] %s\n' "$*"; }
fail() { printf '[deps][ERROR] %s\n' "$*" >&2; exit 1; }

install_apt() {
  run_privileged apt-get update -qq
  run_privileged env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    bash ca-certificates curl dpkg dpkg-dev fakeroot findutils make python3 tar unzip \
    util-linux xz-utils desktop-file-utils binutils pkexec libnotify-bin
}

install_dnf() {
  run_privileged dnf install -y bash ca-certificates curl dpkg findutils make \
    python3 rpm-build tar unzip util-linux xz desktop-file-utils binutils \
    polkit libnotify
}

install_zypper() {
  run_privileged zypper --non-interactive install \
    bash ca-certificates curl dpkg findutils make python3 rpm-build tar unzip \
    util-linux xz desktop-file-utils binutils polkit libnotify-tools
}

install_pacman() {
  run_privileged pacman -Syu --noconfirm --needed base-devel ca-certificates \
    curl dpkg findutils python tar unzip util-linux xz desktop-file-utils \
    polkit libnotify zstd
}

manager="$(detect_package_manager)"
case "$manager" in
  apt) install_apt ;;
  dnf | dnf5) install_dnf ;;
  zypper) install_zypper ;;
  pacman) install_pacman ;;
  rpm-ostree)
    fail 'Use a toolbox or distrobox build environment on rpm-ostree systems.'
    ;;
  *) fail "unsupported package manager: ${manager:-unknown}" ;;
esac

for command in bash curl python3 sha256sum tar; do
  command -v "$command" >/dev/null 2>&1 || fail "required command is unavailable after bootstrap: $command"
done

if ! command -v dpkg-deb >/dev/null 2>&1 && ! command -v ar >/dev/null 2>&1; then
  fail "need dpkg-deb or ar to extract the upstream .deb"
fi

format="$(detect_package_format)"
case "$format" in
  rpm)
    command -v rpmbuild >/dev/null 2>&1 || fail "need rpmbuild to build the Fedora/RHEL package"
    ;;
  deb)
    command -v dpkg-deb >/dev/null 2>&1 || fail "need dpkg-deb to build the Debian/Ubuntu package"
    ;;
  pacman)
    command -v tar >/dev/null 2>&1 || fail "need tar to build the Arch package"
    if ! tar --help 2>/dev/null | grep -q -- '--zstd' && ! command -v zstd >/dev/null 2>&1 && ! command -v xz >/dev/null 2>&1; then
      fail "need zstd or xz to build the Arch package"
    fi
    ;;
esac

info "ready: architecture $(uname -m), package manager ${manager}, format ${format}"
