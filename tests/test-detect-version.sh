#!/usr/bin/env bash
# Unit tests for version detection. Does not download the 110 MB .deb.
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

while IFS= read -r -d '' script; do
  check "bash -n ${script}" bash -n "$script"
done < <(find scripts tests packaging -name '*.sh' -type f -print0)
check "py_compile feed.py" python3 -m py_compile scripts/lib/feed.py
check "py_compile update_state.py" python3 -m py_compile scripts/lib/update_state.py
check "py_compile asar.py" python3 -m py_compile scripts/lib/asar.py
check "js-flags are space-separated" grep -q -- '--js-flags="--optimize-for-size --max-old-space-size=384 --max-semi-space-size=4"' scripts/launcher.sh
if grep -q -- '--js-flags=--optimize-for-size,' scripts/launcher.sh; then
  echo "FAIL launcher still uses comma-joined --js-flags" >&2
  fail=1
else
  echo "ok  launcher does not comma-join --js-flags"
fi
check "launcher keeps renderer awake" grep -q -- '--disable-renderer-backgrounding' scripts/launcher.sh
check "launcher disables background timer throttle" grep -q -- '--disable-background-timer-throttling' scripts/launcher.sh
check "launcher disables occluded-window backgrounding" grep -q -- '--disable-backgrounding-occluded-windows' scripts/launcher.sh
check "launcher sets CHROME_DESKTOP" grep -q 'CHROME_DESKTOP:-grok-bot-linux.desktop' scripts/launcher.sh
check "launcher sets BAMF_DESKTOP_FILE_HINT" grep -q 'BAMF_DESKTOP_FILE_HINT' scripts/launcher.sh
if grep -q -- '--disable-background-networking' scripts/launcher.sh; then
  echo "FAIL launcher still disables background networking (blocks agent events)" >&2
  fail=1
else
  echo "ok  launcher does not disable background networking"
fi
check "port desktop uses notifications" grep -q 'X-GNOME-UsesNotifications=true' scripts/port.sh
check "rpm desktop uses notifications" grep -q 'X-GNOME-UsesNotifications=true' packaging/grokbot-linux.spec
check "native desktop uses notifications" grep -q 'X-GNOME-UsesNotifications=true' scripts/lib/native-package.sh
check "port ships sand.desktop alias" grep -q 'cat >sand.desktop' scripts/port.sh
check "rpm ships sand.desktop alias" grep -q '%{_datadir}/applications/sand.desktop' packaging/grokbot-linux.spec
check "native ships sand.desktop alias" grep -q 'sand.desktop' scripts/lib/native-package.sh
check "launcher sets GIO_LAUNCHED_DESKTOP_FILE" grep -q 'GIO_LAUNCHED_DESKTOP_FILE' scripts/launcher.sh
if grep -Eq '^rm -f chrome_crashpad_handler' scripts/port.sh; then
  echo "FAIL port.sh deletes chrome_crashpad_handler (Electron FATALs on spawn)" >&2
  fail=1
else
  echo "ok  port.sh keeps chrome_crashpad_handler"
fi
check "rpm spec ExclusiveArch x86_64" grep -q '^ExclusiveArch:[[:space:]]*x86_64' packaging/grokbot-linux.spec
check "rpm spec AutoReq no" grep -q '^AutoReq:[[:space:]]*no' packaging/grokbot-linux.spec
check "rpm spec setuid chrome-sandbox" grep -q '%attr(4755,root,root) %{_datadir}/grok-bot-linux/chrome-sandbox' packaging/grokbot-linux.spec
check "rpm spec sand:// MimeType" grep -q 'x-scheme-handler/sand' packaging/grokbot-linux.spec
check "deb builder amd64" grep -q 'Architecture: amd64' scripts/deb.sh
check "deb builder package name" grep -q 'Package: grokbot-linux' scripts/deb.sh
check "pkg builder x86_64" grep -q 'arch = x86_64' scripts/pkg.sh
check "native stage setuid chrome-sandbox" grep -q 'chmod 4755' scripts/lib/native-package.sh
check "bash -n debian postinst" bash -n packaging/debian/postinst
check "bash -n debian prerm" bash -n packaging/debian/prerm
check "bash -n debian postrm" bash -n packaging/debian/postrm

FIXTURE_JSON='{"url":"https://downloads.cursor.com/grokbot/stable/302d75da596fc8d11ee0446a19b31c33c6676c2c/darwin/arm64/Cursor-darwin-arm64.zip","name":"0.24.0"}'
FEED_OUT="$(printf '%s\n' "$FIXTURE_JSON" | python3 scripts/lib/feed.py)"

check "feed version" grep -qx 'version=0.24.0' <<<"$FEED_OUT"
check "feed build_id" grep -qx 'build_id=302d75da596fc8d11ee0446a19b31c33c6676c2c' <<<"$FEED_OUT"
check "feed download_base" grep -qx 'download_base=https://downloads.cursor.com/grokbot/stable' <<<"$FEED_OUT"
check "feed deb_url" grep -qx 'deb_url=https://downloads.cursor.com/grokbot/stable/302d75da596fc8d11ee0446a19b31c33c6676c2c/linux/x64/Grok_Bot_0.24.0.deb' <<<"$FEED_OUT"

if printf 'not json\n' | python3 scripts/lib/feed.py >/dev/null 2>&1; then
  echo "FAIL feed.py accepts invalid JSON" >&2
  fail=1
else
  echo "ok  feed.py rejects invalid JSON"
fi

if printf '{"url":"https://example.com/not-a-cursor-url","name":"0.24.0"}\n' | python3 scripts/lib/feed.py >/dev/null 2>&1; then
  echo "FAIL feed.py accepts invalid url" >&2
  fail=1
else
  echo "ok  feed.py rejects invalid url"
fi

WS_JSON='{"url":"https://downloads.cursor.com/grokbot/stable/302d75da596fc8d11ee0446a19b31c33c6676c2c/darwin/arm64/Cursor-darwin-arm64.zip","name":"  ","version":"0.24.0"}'
WS_OUT="$(printf '%s\n' "$WS_JSON" | python3 scripts/lib/feed.py)"
check "whitespace name falls back to version" grep -qx 'version=0.24.0' <<<"$WS_OUT"

if [[ "${LIVE_DETECT:-}" == "1" ]]; then
  LIVE_OUT="$(bash scripts/detect-version.sh)"
  LIVE_VER="$(printf '%s\n' "$LIVE_OUT" | sed -n 's/^version=//p' | head -n1)"
  LIVE_SHA="$(printf '%s\n' "$LIVE_OUT" | sed -n 's/^build_id=//p' | head -n1)"
  if [[ "$LIVE_VER" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "ok  live version ${LIVE_VER}"
  else
    echo "FAIL live version '${LIVE_VER}'" >&2
    fail=1
  fi
  if [[ "$LIVE_SHA" =~ ^[0-9a-f]{40}$ ]]; then
    echo "ok  live build_id"
  else
    echo "FAIL live build_id '${LIVE_SHA}'" >&2
    fail=1
  fi
  if bash scripts/detect-version.sh 0.0.1 >/dev/null 2>&1; then
    echo "FAIL pin 0.0.1 should not reuse the live feed SHA" >&2
    fail=1
  else
    echo "ok  pin mismatch rejected"
  fi
  orig_build_id="$(tr -d '[:space:]' <BUILD_ID)"
  printf '%s\n' 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa' >BUILD_ID
  SHA_OUT="$(bash scripts/detect-version.sh)" || SHA_OUT=""
  printf '%s\n' "$orig_build_id" >BUILD_ID
  if grep -qx 'is_new=true' <<<"$SHA_OUT"; then
    echo "ok  is_new on BUILD_ID mismatch"
  else
    echo "FAIL expected is_new=true when BUILD_ID differs; got:" >&2
    printf '%s\n' "$SHA_OUT" >&2
    fail=1
  fi
fi

exit "$fail"
