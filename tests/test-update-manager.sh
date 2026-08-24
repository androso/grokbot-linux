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
check "updater notify uses desktop-entry hint" grep -q 'desktop-entry:grok-bot' scripts/update-manager.sh
check "updater reinstalls same NEVRA" grep -q 'dnf reinstall' scripts/update-manager.sh
check "makefile reinstalls same NEVRA" grep -q 'dnf reinstall' Makefile
check "spec Release 2" grep -q '^Release:[[:space:]]*2' packaging/grokbot-linux.spec
check "updater builds from Cursor feeds" grep -q 'scripts/port.sh' scripts/update-manager.sh
check "updater has no GitHub RPM fetch" bash -c '! grep -q fetch_github_rpm scripts/update-manager.sh'
check "repo has no GitHub auto-update workflow" test ! -f .github/workflows/auto-update.yml
check "spec sets chrome-sandbox mode" grep -q 'chmod 4755 %{buildroot}%{_datadir}/grok-bot/chrome-sandbox' packaging/grokbot-linux.spec
check "polkit argv1 install-rpm" grep -q 'install-rpm' packaging/org.grokbot.linux.update.policy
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
