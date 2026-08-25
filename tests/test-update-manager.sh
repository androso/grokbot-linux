#!/usr/bin/env bash
# Tests for native install helpers and the update manager. No .deb download.
set -euo pipefail

ROOT="$(cd "$(dirname "$(readlink -f "$0")")" && cd .. && pwd)"
cd "$ROOT"

fail=0

check() {
  local name="$1"
  shift
  if "$@"; then
    echo "ok  ${name}"
  else
    echo "FAIL ${name}" >&2
    fail=1
  fi
}

check "repo has MIT LICENSE" grep -q 'MIT License' LICENSE
check "makefile has bootstrap-native" grep -q '^bootstrap-native:' Makefile
check "makefile has update-native" grep -q '^update-native:' Makefile
check "makefile has deb target" grep -q '^deb:' Makefile
check "makefile has pkg target" grep -q '^pkg:' Makefile
check "spec ships update-manager" grep -q 'grokbot-update-manager' packaging/grokbot-linux.spec
check "spec ships polkit policy" grep -q 'org.grokbot.linux.update.policy' packaging/grokbot-linux.spec
check "spec ships user unit" grep -q 'grokbot-update-manager.service' packaging/grokbot-linux.spec
check "spec uses shared staging helper" grep -q 'stage-package-tree.sh' packaging/grokbot-linux.spec
check "spec has suse requires" grep -q 'suse_version' packaging/grokbot-linux.spec
check "updater notify uses desktop-entry hint" grep -q 'desktop-entry:grok-bot' scripts/update-manager.sh
check "updater reinstalls same NEVRA" grep -q 'dnf reinstall' scripts/update-manager.sh
check "updater uses zypper force reinstall" grep -q 'zypper --non-interactive install --force' scripts/update-manager.sh
check "install helper reinstalls same NEVRA" grep -q 'dnf reinstall' scripts/install-built-package.sh
check "install helper uses zypper" grep -q 'zypper --non-interactive install' scripts/install-built-package.sh
check "install helper uses apt reinstall" grep -q 'apt-get install -y --allow-downgrades --reinstall' scripts/install-built-package.sh
check "install helper apt allows downgrades" grep -q -- '--allow-downgrades' scripts/install-built-package.sh
check "updater apt allows downgrades" grep -q -- '--allow-downgrades' scripts/update-manager.sh
check "updater retains installed package suffix" grep -q 'installed\${suffix}' scripts/update-manager.sh
check "install helper uses pacman -U" grep -q 'pacman -U --noconfirm' scripts/install-built-package.sh
check "spec Release 3" grep -q '^Release:[[:space:]]*3' packaging/grokbot-linux.spec
check "updater builds from Cursor feeds" grep -q 'scripts/port.sh' scripts/update-manager.sh
check "updater builds deb packages" grep -q 'scripts/deb.sh' scripts/update-manager.sh
check "updater builds pacman packages" grep -q 'scripts/pkg.sh' scripts/update-manager.sh
check "updater has no GitHub RPM fetch" bash -c '! grep -q fetch_github_rpm scripts/update-manager.sh'
check "repo has no GitHub auto-update workflow" test ! -f .github/workflows/auto-update.yml
check "staging sets chrome-sandbox mode" grep -q 'chmod 4755' scripts/lib/stage-package-tree.sh
check "polkit argv1 install-rpm" grep -q 'install-rpm' packaging/org.grokbot.linux.update.policy
check "polkit argv1 install-deb" grep -q 'install-deb' packaging/org.grokbot.linux.update.policy
check "polkit argv1 install-pacman" grep -q 'install-pacman' packaging/org.grokbot.linux.update.policy
check "shared desktop file exists" test -f packaging/grok-bot.desktop
check "shared sand desktop file exists" test -f packaging/sand.desktop
check "PKGBUILD template exists" test -f packaging/PKGBUILD.in
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

printf 'ID=fedora\nID_LIKE="rhel centos fedora"\nVERSION_ID=44\n' >"$TMP/os-release-fedora"
check "detect helper fedora rpm" bash -c '
  source scripts/lib/linux-target-detect.sh
  OS_RELEASE_FILE="$1"
  fmt="$(detect_package_format)"
  test "$fmt" = rpm
' bash "$TMP/os-release-fedora"

printf 'ID=ubuntu\nID_LIKE=debian\nVERSION_ID=24.04\n' >"$TMP/os-release-ubuntu"
check "detect helper ubuntu deb" bash -c '
  source scripts/lib/linux-target-detect.sh
  OS_RELEASE_FILE="$1"
  fmt="$(detect_package_format)"
  test "$fmt" = deb
' bash "$TMP/os-release-ubuntu"

printf 'ID=arch\nID_LIKE=archlinux\n' >"$TMP/os-release-arch"
check "detect helper arch pacman" bash -c '
  source scripts/lib/linux-target-detect.sh
  OS_RELEASE_FILE="$1"
  fmt="$(detect_package_format)"
  test "$fmt" = pacman
' bash "$TMP/os-release-arch"

printf 'ID=opensuse-tumbleweed\nID_LIKE="suse opensuse"\n' >"$TMP/os-release-suse"
check "detect helper opensuse rpm" bash -c '
  source scripts/lib/linux-target-detect.sh
  OS_RELEASE_FILE="$1"
  fmt="$(detect_package_format)"
  test "$fmt" = rpm
' bash "$TMP/os-release-suse"

check "detect helper live host format" bash -c '
  source scripts/lib/linux-target-detect.sh
  fmt="$(detect_package_format)"
  case "$fmt" in
    rpm | deb | pacman) exit 0 ;;
    *) exit 1 ;;
  esac
'

# select-latest-package: newest mtime wins
touch -d '2020-01-01' "$TMP/grokbot-linux-0.1.0-1.fc44.x86_64.rpm"
sleep 0.01
touch "$TMP/grokbot-linux-0.2.0-1.fc44.x86_64.rpm"
latest="$(bash scripts/select-latest-package.sh "$TMP/grokbot-linux-*.rpm")"
check "select-latest-package newest" test "$latest" = "$TMP/grokbot-linux-0.2.0-1.fc44.x86_64.rpm"

STATE="$TMP/state.json"
python3 scripts/lib/update_state.py init "$STATE" >/dev/null
check "update_state init idle" grep -q '"status": "idle"' "$STATE"
printf '{"status":"ready_to_install","candidate_version":"0.24.0"}\n' | python3 scripts/lib/update_state.py merge "$STATE" >/dev/null
check "update_state merge" grep -q '"candidate_version": "0.24.0"' "$STATE"

export GROKBOT_STATE_DIR="$TMP/state"
export GROKBOT_CACHE_DIR="$TMP/cache"
export GROKBOT_CONFIG_DIR="$TMP/config"
export GROKBOT_APP_BIN="$TMP/no-such-bin"
mkdir -p "$GROKBOT_STATE_DIR" "$GROKBOT_CACHE_DIR" "$GROKBOT_CONFIG_DIR"
STATUS_JSON="$(bash scripts/update-manager.sh status --json)"
check "update-manager status json" grep -q '"status": "idle"' <<<"$STATUS_JSON"
check "update-manager help" bash scripts/update-manager.sh --help
if bash scripts/update-manager.sh install-rpm /tmp/not-a-package.rpm >/dev/null 2>&1; then
  echo "FAIL update-manager install-rpm rejects unprivileged" >&2
  fail=1
else
  echo "ok  update-manager install-rpm rejects unprivileged"
fi
if bash scripts/update-manager.sh install-deb /tmp/not-a-package.deb >/dev/null 2>&1; then
  echo "FAIL update-manager install-deb rejects unprivileged" >&2
  fail=1
else
  echo "ok  update-manager install-deb rejects unprivileged"
fi
if bash scripts/update-manager.sh install-pacman /tmp/not-a-package.pkg.tar.zst >/dev/null 2>&1; then
  echo "FAIL update-manager install-pacman rejects unprivileged" >&2
  fail=1
else
  echo "ok  update-manager install-pacman rejects unprivileged"
fi

FAKE_RPM="$TMP/cache/packages/evil.rpm"
mkdir -p "$TMP/cache/packages"
printf 'not-an-rpm\n' >"$FAKE_RPM"
if bash scripts/update-manager.sh install-rpm "$FAKE_RPM" >/dev/null 2>&1; then
  echo "FAIL update-manager install-rpm rejects non-root even for fake rpm" >&2
  fail=1
else
  echo "ok  update-manager install-rpm requires root"
fi

DIAG="$(bash scripts/update-manager.sh diagnose --json)"
check "diagnose includes builder_root" grep -q 'builder_root' <<<"$DIAG"
check "diagnose app_running false" grep -q '"app_running": false' <<<"$DIAG"

if command -v dpkg-deb >/dev/null 2>&1; then
  FAKE_PAYLOAD="$TMP/Grok_Bot_0.0.0_linux_x64"
  mkdir -p "$FAKE_PAYLOAD"
  printf 'stub-bin\n' >"$FAKE_PAYLOAD/grok-bot.bin"
  chmod 755 "$FAKE_PAYLOAD/grok-bot.bin"
  printf 'sandbox\n' >"$FAKE_PAYLOAD/chrome-sandbox"
  chmod 755 "$FAKE_PAYLOAD/chrome-sandbox"
  printf 'png\n' >"$FAKE_PAYLOAD/grok-bot.png"
  mkdir -p "$TMP/dist"
  tar -C "$TMP" -czf "$TMP/dist/Grok_Bot_0.0.0_linux_x64.tar.gz" Grok_Bot_0.0.0_linux_x64
  FAKE_BUILD_ID="0123456789abcdef0123456789abcdef01234567"
  if GROKBOT_DIST_DIR="$TMP/dist" PACKAGE_WITH_UPDATER=0 \
    bash scripts/deb.sh 0.0.0 "$FAKE_BUILD_ID" >"$TMP/deb-out" 2>"$TMP/deb-err"; then
    DEB_FILE="$(cat "$TMP/deb-out")"
    check "deb.sh wrote a package" test -f "$DEB_FILE"
    check "deb package name" bash -c 'test "$(dpkg-deb -f "$1" Package)" = grokbot-linux' bash "$DEB_FILE"
    check "deb architecture amd64" bash -c 'test "$(dpkg-deb -f "$1" Architecture)" = amd64' bash "$DEB_FILE"
    check "deb version has revision" bash -c 'dpkg-deb -f "$1" Version | grep -q "^0.0.0-"' bash "$DEB_FILE"
    if command -v fakeroot >/dev/null 2>&1; then
      check "deb chrome-sandbox is setuid" bash -c '
        dpkg-deb -c "$1" | grep -q "^-rwsr-xr-x.*chrome-sandbox"
      ' bash "$DEB_FILE"
    fi
  else
    echo "FAIL deb.sh fake tarball build" >&2
    cat "$TMP/deb-err" >&2 || true
    fail=1
  fi
else
  echo "skip deb.sh fake tarball (no dpkg-deb)"
fi

if [[ "$fail" -ne 0 ]]; then
  exit 1
fi
exit 0
