#!/usr/bin/env bash
# Tests for native install helpers and the update manager. No .deb download.
set -euo pipefail

ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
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
check "spec ships update-manager" grep -q 'grokbot-update-manager' packaging/grokbot-linux.spec
check "spec ships polkit policy" grep -q 'org.grokbot.linux.update.policy' packaging/grokbot-linux.spec
check "spec ships user unit" grep -q 'grokbot-update-manager.service' packaging/grokbot-linux.spec
check "updater notify uses desktop-entry hint" grep -q 'desktop-entry:grok-bot-linux' scripts/update-manager.sh
check "native installer reinstalls same NEVRA" grep -q 'dnf reinstall' scripts/lib/native-package.sh
check "native installer reinstalls same deb" grep -q -- '--reinstall' scripts/lib/native-package.sh
check "native installer uses pacman -U" grep -q 'pacman -U' scripts/lib/native-package.sh
check "makefile builds deb" grep -q 'bash scripts/deb.sh' Makefile
check "makefile builds pkg" grep -q 'bash scripts/pkg.sh' Makefile
check "makefile dispatches deb" grep -q 'deb) $(MAKE) deb' Makefile
check "makefile dispatches pacman" grep -q 'pacman) $(MAKE) pkg' Makefile
check "native release default 4" grep -q 'GROKBOT_NATIVE_RELEASE:-4' scripts/lib/native-package.sh
check "updater notify says Quit" grep -q 'Quit Grok Bot (File → Quit or Ctrl+Q) to install the update.' scripts/update-manager.sh
check "updater builds from Cursor feeds" grep -q 'scripts/port.sh' scripts/update-manager.sh
check "updater builds native format" grep -q 'grokbot_native_build' scripts/update-manager.sh
check "updater retains package extension" grep -q 'installed.deb' scripts/update-manager.sh
check "deb depends on libxss1" grep -q 'libxss1' scripts/deb.sh
check "updater has no GitHub RPM fetch" bash -c '! grep -q fetch_github_rpm scripts/update-manager.sh'
check "repo has no GitHub auto-update workflow" test ! -f .github/workflows/auto-update.yml
check "spec sets chrome-sandbox mode" grep -q 'chmod 4755 %{buildroot}%{_datadir}/grok-bot-linux/chrome-sandbox' packaging/grokbot-linux.spec
check "polkit argv1 install-rpm" grep -q 'install-rpm' packaging/org.grokbot.linux.update.policy
check "polkit argv1 install-package" grep -q 'install-package' packaging/org.grokbot.linux.update.policy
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

printf 'ID=debian\nID_LIKE=debian\nVERSION_ID=13\n' >"$TMP/os-release-debian"
check "detect helper debian deb" bash -c '
  source scripts/lib/linux-target-detect.sh
  OS_RELEASE_FILE="$1"
  fmt="$(detect_package_format)"
  test "$fmt" = deb
' bash "$TMP/os-release-debian"

printf 'ID=linuxmint\nID_LIKE="debian ubuntu"\nVERSION_ID=22\n' >"$TMP/os-release-mint"
check "detect helper mint deb" bash -c '
  source scripts/lib/linux-target-detect.sh
  OS_RELEASE_FILE="$1"
  fmt="$(detect_package_format)"
  test "$fmt" = deb
' bash "$TMP/os-release-mint"

printf 'ID=arch\nID_LIKE=archlinux\n' >"$TMP/os-release-arch"
check "detect helper arch pacman" bash -c '
  source scripts/lib/linux-target-detect.sh
  OS_RELEASE_FILE="$1"
  fmt="$(detect_package_format)"
  test "$fmt" = pacman
' bash "$TMP/os-release-arch"

printf 'ID=cachyos\nID_LIKE=arch\n' >"$TMP/os-release-cachyos"
check "detect helper cachyos pacman" bash -c '
  source scripts/lib/linux-target-detect.sh
  OS_RELEASE_FILE="$1"
  fmt="$(detect_package_format)"
  test "$fmt" = pacman
' bash "$TMP/os-release-cachyos"

check "artifact glob deb" bash -c '
  source scripts/lib/native-package.sh
  base="$(basename "$(grokbot_artifact_glob deb)")"
  test "$base" = "grokbot-linux_*.deb"
'
check "artifact glob pacman" bash -c '
  source scripts/lib/native-package.sh
  base="$(basename "$(grokbot_artifact_glob pacman)")"
  test "$base" = "grokbot-linux-*.pkg.tar.*"
'

check "detect helper live host rpm" bash -c '
  source scripts/lib/linux-target-detect.sh
  fmt="$(detect_package_format)"
  test "$fmt" = rpm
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

if [[ "$fail" -ne 0 ]]; then
  exit 1
fi
exit 0
