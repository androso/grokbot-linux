#!/usr/bin/env bash
# Inject presence overlay into a tiny fixture asar. No upstream download.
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

TMP="$(mktemp -d "${TMPDIR:-/tmp}/grokbot-inject-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

ASAR_PY="$ROOT/scripts/lib/asar.py"
INJECT="$ROOT/scripts/lib/inject-presence.sh"

make_fixture() {
  local dest="$1"
  local main="${2:-main.cjs}"
  mkdir -p "${dest}/nested"
  cat >"${dest}/package.json" <<EOF
{
  "name": "sand",
  "main": "${main}"
}
EOF
  printf 'module.exports = {}\n' >"${dest}/main.cjs"
  printf 'payload\n' >"${dest}/nested/file.txt"
}

pack_python() {
  python3 "$ASAR_PY" pack "$1" "$2"
}

extract_python() {
  python3 "$ASAR_PY" extract "$1" "$2"
}

unpacked_count() {
  python3 - "$ROOT/scripts/lib/asar.py" "$1" <<'PY'
import importlib.util, sys
from pathlib import Path
spec = importlib.util.spec_from_file_location("grokbot_asar", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
entries = mod.file_entries(mod.read_header(Path(sys.argv[2]))[0])
print(sum(1 for e in entries.values() if e.get("unpacked")))
PY
}

add_unpacked_entry() {
  python3 - "$ROOT/scripts/lib/asar.py" "$1" <<'PY'
import importlib.util, sys
from pathlib import Path
spec = importlib.util.spec_from_file_location("grokbot_asar", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
src = Path(sys.argv[2])
header, offset = mod.read_header(src)
header["files"]["native.node"] = {"size": 4, "unpacked": True}
body = src.read_bytes()[offset:]
mod._write_archive(src, header, body)
PY
}

stage_from_dir() {
  local dir="$1"
  local stage="$2"
  mkdir -p "${stage}/resources"
  pack_python "$dir" "${stage}/resources/app.asar"
}

make_fixture "$TMP/round/src"
pack_python "$TMP/round/src" "$TMP/round/app.asar"
extract_python "$TMP/round/app.asar" "$TMP/round/out"
check "python asar round-trip main" grep -q 'module.exports' "$TMP/round/out/main.cjs"
check "python asar round-trip nested" grep -qx 'payload' "$TMP/round/out/nested/file.txt"
check "port.sh injects before tar" python3 - <<'PY'
from pathlib import Path
text = Path("scripts/port.sh").read_text(encoding="utf-8")
inject = text.find("inject-presence.sh")
tarball = text.find("tar -czf")
assert inject != -1, "port.sh does not call inject-presence.sh"
assert tarball != -1, "port.sh has no tar -czf"
assert inject < tarball, "inject-presence.sh must run before tar -czf"
PY
check "update builder copies overlay" grep -q 'staging}/presence/' scripts/lib/native-package.sh

STAGE="$TMP/stage-once"
stage_from_dir "$TMP/round/src" "$STAGE"
FIRST="$(bash "$INJECT" "$STAGE" 2>&1)" || {
  echo "FAIL inject once: ${FIRST}" >&2
  fail=1
  FIRST=""
}
check "inject once" test -n "$FIRST"
extract_python "${STAGE}/resources/app.asar" "$TMP/once"
check "overlay is asar main" grep -q '"main": "grokbot-presence.cjs"' "$TMP/once/package.json"
check "upstream main preserved" grep -q '"upstreamMain": "main.cjs"' "$TMP/once/package.json"
check "overlay file present" test -f "$TMP/once/grokbot-presence.cjs"
check "nested payload preserved" grep -qx 'payload' "$TMP/once/nested/file.txt"
check "upstream entry preserved" grep -q 'module.exports' "$TMP/once/main.cjs"

SECOND="$(bash "$INJECT" "$STAGE" 2>&1)" || {
  echo "FAIL inject twice: ${SECOND}" >&2
  fail=1
  SECOND=""
}
check "inject twice no-op" grep -q 'already injected; skipping' <<<"$SECOND"
extract_python "${STAGE}/resources/app.asar" "$TMP/twice"
check "second run keeps overlay main" grep -q '"main": "grokbot-presence.cjs"' "$TMP/twice/package.json"

UNPACKED="$TMP/unpacked"
mkdir -p "${UNPACKED}/resources"
pack_python "$TMP/round/src" "${UNPACKED}/resources/app.asar"
add_unpacked_entry "${UNPACKED}/resources/app.asar"
check "fixture has unpacked entry" test "$(unpacked_count "${UNPACKED}/resources/app.asar")" = 1
UNPACKED_OUT="$(bash "$INJECT" "$UNPACKED" 2>&1)" || {
  echo "FAIL inject preserves unpacked: ${UNPACKED_OUT}" >&2
  fail=1
}
check "inject keeps unpacked entry" test "$(unpacked_count "${UNPACKED}/resources/app.asar")" = 1

SELF="$TMP/self"
mkdir -p "${SELF}/resources" "$TMP/selfsrc"
cat >"$TMP/selfsrc/package.json" <<'EOF'
{
  "name": "sand",
  "main": "grokbot-presence.cjs"
}
EOF
printf 'loop\n' >"$TMP/selfsrc/grokbot-presence.cjs"
pack_python "$TMP/selfsrc" "${SELF}/resources/app.asar"
if bash "$INJECT" "$SELF" >/dev/null 2>"$TMP/self.err"; then
  echo "FAIL refuse self-pointing main (command succeeded)" >&2
  fail=1
else
  echo "ok  refuse self-pointing main"
fi
check "self-pointing error mentions overlay" grep -q 'without a safe grokbotPresence.upstreamMain' "$TMP/self.err"

FAKE_BIN_DIR="$TMP/fuse-on"
mkdir -p "${FAKE_BIN_DIR}/resources"
cp "${STAGE}/resources/app.asar" "${FAKE_BIN_DIR}/resources/app.asar"
python3 - "${FAKE_BIN_DIR}/grok-bot.bin" <<'PY'
from pathlib import Path
import sys
sentinel = b"dL7pKGdnNz796PbbjQWNKmHXBZaB9tsX"
wire = bytes([1, 9]) + b"101110011"
Path(sys.argv[1]).write_bytes(b"head" + sentinel + wire + b"tail")
PY
if bash "$INJECT" "$FAKE_BIN_DIR" >/dev/null 2>"$TMP/fuse.err"; then
  echo "FAIL integrity fuse enabled should fail inject" >&2
  fail=1
else
  echo "ok  refuse enabled asar integrity fuse"
fi
check "integrity fuse error names the fuse" grep -q 'EnableEmbeddedAsarIntegrityValidation' "$TMP/fuse.err"

LIVE_ASAR="/usr/share/grok-bot-linux/resources/app.asar"
if [[ -f "$LIVE_ASAR" ]]; then
  LIVE="$TMP/live"
  mkdir -p "${LIVE}/resources"
  cp "$LIVE_ASAR" "${LIVE}/resources/app.asar"
  BEFORE_UNPACKED="$(unpacked_count "${LIVE}/resources/app.asar")"
  LIVE_OUT="$(bash "$INJECT" "$LIVE" 2>&1)" || {
    echo "FAIL live asar inject: ${LIVE_OUT}" >&2
    fail=1
    LIVE_OUT=""
  }
  check "live asar inject" test -n "$LIVE_OUT"
  check "live asar keeps unpacked count" test "$(unpacked_count "${LIVE}/resources/app.asar")" = "$BEFORE_UNPACKED"
  python3 - "$ROOT/scripts/lib/asar.py" "${LIVE}/resources/app.asar" <<'PY' || fail=1
import importlib.util, json, sys
from pathlib import Path
spec = importlib.util.spec_from_file_location("grokbot_asar", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
asar = Path(sys.argv[2])
pkg = json.loads(mod.read_file(asar, "package.json"))
assert pkg.get("main") == "grokbot-presence.cjs", pkg.get("main")
assert (pkg.get("grokbotPresence") or {}).get("upstreamMain") == "dist/electron-main/main.cjs"
assert "grokbot-presence.cjs" in mod.file_entries(mod.read_header(asar)[0])
print("ok  live asar overlay main")
PY
else
  echo "ok  live asar inject skipped (payload not installed)"
fi

if [[ "$fail" -ne 0 ]]; then
  exit 1
fi
exit 0
