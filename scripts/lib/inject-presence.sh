#!/usr/bin/env bash
# Inject presence/grokbot-presence.cjs as the asar package.json main.
set -euo pipefail
unset CDPATH

_GROKBOT_LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GROKBOT_REPO_ROOT="$(cd "${_GROKBOT_LIB}/../.." && pwd)"
ASAR_PY="${_GROKBOT_LIB}/asar.py"
OVERLAY_SRC="${GROKBOT_REPO_ROOT}/presence/grokbot-presence.cjs"
OVERLAY_NAME="grokbot-presence.cjs"
FUSE_SENTINEL="dL7pKGdnNz796PbbjQWNKmHXBZaB9tsX"
FUSE_INTEGRITY_INDEX=4

if [[ "$#" -ne 1 ]]; then
  echo "usage: $0 <stage-dir>" >&2
  exit 2
fi

STAGE="$1"
ASAR="${STAGE}/resources/app.asar"
BIN="${STAGE}/grok-bot.bin"

die() {
  echo "error: $*" >&2
  exit 1
}

[[ -f "$OVERLAY_SRC" ]] || die "overlay missing: ${OVERLAY_SRC}"
[[ -f "$ASAR" ]] || die "asar missing: ${ASAR}"

asar_read() {
  python3 "$ASAR_PY" read "$1" "$2"
}

fail_if_integrity_fuse_enabled() {
  local bin="$1"
  [[ -f "$bin" ]] || return 0
  python3 - "$bin" "$FUSE_SENTINEL" "$FUSE_INTEGRITY_INDEX" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
sentinel = sys.argv[2].encode("ascii")
index = int(sys.argv[3])
data = path.read_bytes()
pos = data.find(sentinel)
if pos < 0:
    raise SystemExit(0)
start = pos + len(sentinel)
if start + 2 > len(data):
    raise SystemExit(0)
length = data[start + 1]
wire = data[start + 2 : start + 2 + length]
if index >= len(wire):
    raise SystemExit(0)
if wire[index] == 0x31:
    print(
        "error: grok-bot.bin has EnableEmbeddedAsarIntegrityValidation enabled; refusing to rewrite app.asar",
        file=sys.stderr,
    )
    raise SystemExit(1)
PY
}

normalize_main() {
  local value="$1"
  value="${value#./}"
  printf '%s\n' "$value"
}

overlay_hash() {
  sha256sum "$OVERLAY_SRC" | awk '{print $1}'
}

json_get() {
  python3 - "$1" "$2" <<'PY'
import json, sys
pkg = json.loads(sys.argv[1])
path = sys.argv[2].split(".")
cur = pkg
for key in path:
    if not isinstance(cur, dict) or key not in cur:
        raise SystemExit(0)
    cur = cur[key]
if cur is None:
    raise SystemExit(0)
print(cur)
PY
}

rewrite_package_json() {
  local pkg_path="$1" upstream="$2" digest="$3"
  python3 - "$pkg_path" "$upstream" "$digest" "$OVERLAY_NAME" <<'PY'
import json, sys
from pathlib import Path

path = Path(sys.argv[1])
upstream = sys.argv[2]
digest = sys.argv[3]
overlay = sys.argv[4]
pkg = json.loads(path.read_text(encoding="utf-8"))
pkg["main"] = overlay
pkg["grokbotPresence"] = {"upstreamMain": upstream, "payloadSha256": digest}
path.write_text(json.dumps(pkg, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
PY
}

header_preserved() {
  local before="$1" after="$2"
  python3 - "$before" "$after" "$OVERLAY_NAME" "$ASAR_PY" <<'PY'
import importlib.util
import sys
from pathlib import Path

spec = importlib.util.spec_from_file_location("grokbot_asar", sys.argv[4])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
overlay = sys.argv[3]
left = mod.file_entries(mod.read_header(Path(sys.argv[1]))[0])
right = mod.file_entries(mod.read_header(Path(sys.argv[2]))[0])
if overlay not in right:
    print("error: overlay missing after inject", file=sys.stderr)
    raise SystemExit(1)
if set(left) - {overlay} != set(right) - {overlay}:
    print("error: asar inject changed the file list besides the overlay", file=sys.stderr)
    raise SystemExit(1)
if {n for n, e in left.items() if e.get("unpacked")} != {n for n, e in right.items() if e.get("unpacked")}:
    print("error: unpacked asar entries were not preserved", file=sys.stderr)
    raise SystemExit(1)
PY
}

fail_if_integrity_fuse_enabled "$BIN"

DIGEST="$(overlay_hash)"
PKG_JSON="$(asar_read "$ASAR" package.json)"
MAIN="$(json_get "$PKG_JSON" main)"
MAIN="$(normalize_main "$MAIN")"
UPSTREAM="$(json_get "$PKG_JSON" grokbotPresence.upstreamMain)"
UPSTREAM="$(normalize_main "$UPSTREAM")"
HASH="$(json_get "$PKG_JSON" grokbotPresence.payloadSha256)"

if [[ "$MAIN" == "$OVERLAY_NAME" ]]; then
  if [[ -z "$UPSTREAM" || "$UPSTREAM" == "$OVERLAY_NAME" ]]; then
    die "asar main already points at ${OVERLAY_NAME} without a safe grokbotPresence.upstreamMain"
  fi
  if [[ "$HASH" == "$DIGEST" ]]; then
    echo "presence overlay already injected; skipping" >&2
    exit 0
  fi
fi

if [[ "$MAIN" != "$OVERLAY_NAME" ]]; then
  UPSTREAM="$MAIN"
fi
[[ -n "$UPSTREAM" && "$UPSTREAM" != "$OVERLAY_NAME" ]] || die "refusing self-pointing asar main"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/grokbot-inject-presence.XXXXXX")"
cleanup() {
  rm -rf "$WORK"
}
trap cleanup EXIT

PKG_PATH="${WORK}/package.json"
printf '%s\n' "$PKG_JSON" >"$PKG_PATH"
rewrite_package_json "$PKG_PATH" "$UPSTREAM" "$DIGEST"
PACKED="${WORK}/app.asar"
python3 "$ASAR_PY" replace "$ASAR" "$PACKED" \
  "package.json=${PKG_PATH}" \
  "${OVERLAY_NAME}=${OVERLAY_SRC}"
header_preserved "$ASAR" "$PACKED"
python3 - "$ASAR_PY" "$PACKED" "$OVERLAY_NAME" "$UPSTREAM" "$DIGEST" <<'PY' || die "packed package.json is not a presence overlay"
import importlib.util, json, sys
from pathlib import Path
spec = importlib.util.spec_from_file_location("grokbot_asar", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
pkg = json.loads(mod.read_file(Path(sys.argv[2]), "package.json"))
assert pkg.get("main") == sys.argv[3]
meta = pkg.get("grokbotPresence") or {}
assert meta.get("upstreamMain") == sys.argv[4]
assert meta.get("payloadSha256") == sys.argv[5]
assert sys.argv[3] in mod.file_entries(mod.read_header(Path(sys.argv[2]))[0])
PY
cp -a "$PACKED" "$ASAR"
echo "injected presence overlay (upstream ${UPSTREAM})" >&2
