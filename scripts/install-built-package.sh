#!/usr/bin/env bash
# Install the newest native package from dist/ for this host.
set -euo pipefail
unset CDPATH

REPO_ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
# shellcheck disable=SC1091
source "${REPO_ROOT}/scripts/lib/linux-target-detect.sh"

run_privileged() {
  if [[ "$(id -u)" -eq 0 ]]; then
    "$@"
  else
    "${REPO_ROOT}/scripts/sudo-with-alert.sh" "$@"
  fi
}

latest() {
  "${REPO_ROOT}/scripts/select-latest-package.sh" "$1"
}

app_is_running() {
  local pid exe
  for pid in /proc/[0-9]*; do
    exe="$(readlink "$pid/exe" 2>/dev/null || true)"
    if [[ "$exe" == /usr/share/grok-bot/grok-bot.bin ]]; then
      return 0
    fi
  done
  return 1
}

format="$(detect_package_format)"
manager="$(detect_package_manager)"

case "$format" in
  rpm)
    artifact="${RPM:-$(latest "${REPO_ROOT}/dist/grokbot-linux-*.rpm")}"
    ;;
  deb)
    artifact="${DEB:-$(latest "${REPO_ROOT}/dist/grokbot-linux_*.deb")}"
    ;;
  pacman)
    artifact="${PKG:-$(latest "${REPO_ROOT}/dist/grokbot-linux-*.pkg.tar.*")}"
    ;;
  *)
    echo "No supported package manager found. Extract the tarball instead." >&2
    exit 1
    ;;
esac

[[ -n "$artifact" && -f "$artifact" ]] || {
  echo "error: no package artifact found for format ${format}" >&2
  exit 1
}

if [[ -x /usr/share/grok-bot/grok-bot.bin ]] && app_is_running; then
  echo "error: close Grok Bot before installing the package" >&2
  exit 1
fi

case "$format" in
  rpm)
    case "$manager" in
      zypper)
        nevra="$(rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' "$artifact")"
        if rpm -q "$nevra" >/dev/null 2>&1; then
          run_privileged zypper --non-interactive install --force "$artifact"
        else
          run_privileged zypper --non-interactive install "$artifact"
        fi
        ;;
      dnf | dnf5)
        dnf_bin=dnf
        if [[ "$manager" == "dnf5" ]] && command -v dnf5 >/dev/null 2>&1; then
          dnf_bin=dnf5
        elif ! command -v dnf >/dev/null 2>&1 && command -v dnf5 >/dev/null 2>&1; then
          dnf_bin=dnf5
        fi
        nevra="$(rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' "$artifact")"
        if rpm -q "$nevra" >/dev/null 2>&1; then
          run_privileged "$dnf_bin" reinstall -y "$artifact"
        else
          run_privileged "$dnf_bin" install -y "$artifact"
        fi
        ;;
      *)
        if command -v dnf >/dev/null 2>&1; then
          nevra="$(rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' "$artifact")"
          if rpm -q "$nevra" >/dev/null 2>&1; then
            run_privileged dnf reinstall -y "$artifact"
          else
            run_privileged dnf install -y "$artifact"
          fi
        elif command -v dnf5 >/dev/null 2>&1; then
          nevra="$(rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' "$artifact")"
          if rpm -q "$nevra" >/dev/null 2>&1; then
            run_privileged dnf5 reinstall -y "$artifact"
          else
            run_privileged dnf5 install -y "$artifact"
          fi
        else
          run_privileged rpm -Uvh --force "$artifact"
        fi
        ;;
    esac
    ;;
  deb)
    if dpkg-query -W grokbot-linux >/dev/null 2>&1; then
      run_privileged env DEBIAN_FRONTEND=noninteractive apt-get install -y --allow-downgrades --reinstall "$artifact"
    else
      run_privileged env DEBIAN_FRONTEND=noninteractive apt-get install -y --allow-downgrades "$artifact"
    fi
    ;;
  pacman)
    run_privileged pacman -U --noconfirm "$artifact"
    ;;
esac
