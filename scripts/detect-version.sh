#!/usr/bin/env bash
# Discover the current Grok Bot linux-x64 .deb from Cursor update feeds.
set -euo pipefail
unset CDPATH

REPO_ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
FEED_PY="${REPO_ROOT}/scripts/lib/feed.py"

for cmd in curl python3; do
  command -v "$cmd" >/dev/null 2>&1 || {
    echo "error: missing required command: ${cmd}" >&2
    exit 1
  }
done

FEEDS=(
  "https://api2.cursor.sh/updates/api/update/darwin-arm64/sand/0.0.0/stable"
  "https://api2.cursor.sh/updates/api/update/darwin-x64/sand/0.0.0/stable"
  "https://api2.cursor.sh/updates/api/update/win32-x64/sand/0.0.0/stable"
)

PIN="${1:-${INPUT_VERSION:-}}"
PIN="${PIN#v}"

field() {
  printf '%s\n' "$1" | sed -n "s/^${2}=//p" | head -n1
}

read_current_version() {
  local path="${REPO_ROOT}/VERSION"
  if [[ ! -f "$path" ]]; then
    printf '%s\n' "0.0.0"
    return
  fi
  local value
  value="$(tr -d '[:space:]' <"$path")"
  if [[ -z "$value" ]]; then
    printf '%s\n' "0.0.0"
    return
  fi
  printf '%s\n' "$value"
}

read_current_build_id() {
  local path="${REPO_ROOT}/BUILD_ID"
  if [[ ! -f "$path" ]]; then
    return
  fi
  tr -d '[:space:]' <"$path"
}

head_ok() {
  local url="$1"
  curl --head --fail --silent --show-error --location --max-time 15 \
    --output /dev/null "$url"
}

query_feeds() {
  local url code tmp rc
  tmp="$(mktemp)"
  rc=1
  for url in "${FEEDS[@]}"; do
    echo "querying ${url}" >&2
    code="$(curl --silent --show-error --location --max-time 15 \
      --output "$tmp" --write-out '%{http_code}' "$url" || true)"
    if [[ "$code" != "200" ]]; then
      echo "skip ${url} (HTTP ${code:-000})" >&2
      continue
    fi
    if python3 "$FEED_PY" <"$tmp"; then
      rc=0
      break
    fi
    echo "skip ${url} (unparseable JSON)" >&2
  done
  rm -f "$tmp"
  return "$rc"
}

if [[ -n "${GROKBOT_CURRENT_VERSION:-}" ]]; then
  CURRENT_VERSION="$(printf '%s' "$GROKBOT_CURRENT_VERSION" | tr -d '[:space:]')"
else
  CURRENT_VERSION="$(read_current_version)"
fi
if [[ -n "${GROKBOT_CURRENT_BUILD_ID:-}" ]]; then
  RECORDED_BUILD_ID="$(printf '%s' "$GROKBOT_CURRENT_BUILD_ID" | tr -d '[:space:]')"
else
  RECORDED_BUILD_ID="$(read_current_build_id)"
fi

if ! PARSED="$(query_feeds)"; then
  echo "error: update API unavailable" >&2
  exit 1
fi

FEED_VERSION="$(field "$PARSED" version)"
BUILD_ID="$(field "$PARSED" build_id)"
DOWNLOAD_BASE="$(field "$PARSED" download_base)"
DEB_URL="$(field "$PARSED" deb_url)"

if [[ -z "$FEED_VERSION" || -z "$BUILD_ID" || -z "$DOWNLOAD_BASE" || -z "$DEB_URL" ]]; then
  echo "error: update API unavailable" >&2
  exit 1
fi

VERSION="$FEED_VERSION"

if [[ -n "$PIN" ]]; then
  VERSION="$PIN"
  if [[ "$PIN" != "$FEED_VERSION" ]]; then
    # Do not glue the live feed SHA onto a different version's filename.
    # A rebuild of VERSION (dispatch pin == VERSION file) may use the SHA
    # we already recorded in BUILD_ID — that pair is known-good, not mismatched.
    if [[ "$PIN" == "$CURRENT_VERSION" && "$RECORDED_BUILD_ID" =~ ^[0-9a-f]{40}$ ]]; then
      BUILD_ID="$RECORDED_BUILD_ID"
      DEB_URL="${DOWNLOAD_BASE}/${BUILD_ID}/linux/x64/Grok_Bot_${VERSION}.deb"
      echo "rebuild of ${PIN}: feed is ${FEED_VERSION}, using recorded build_id ${BUILD_ID}" >&2
    else
      echo "error: pinned ${PIN} != feed ${FEED_VERSION}; cannot reuse mismatched buildId ${BUILD_ID}" >&2
      echo "error: ${DOWNLOAD_BASE}/<buildId>/linux/x64/Grok_Bot_${PIN}.deb" >&2
      exit 1
    fi
  fi
fi

if ! head_ok "$DEB_URL"; then
  echo "error: linux .deb not available: ${DEB_URL}" >&2
  exit 1
fi

# New if we would emit a different version, or the same version at a new SHA.
IS_NEW=false
if [[ "$VERSION" != "$CURRENT_VERSION" ]]; then
  IS_NEW=true
elif [[ -n "$RECORDED_BUILD_ID" && "$BUILD_ID" != "$RECORDED_BUILD_ID" ]]; then
  IS_NEW=true
fi

REBUILD=false
if [[ -n "$PIN" && "$PIN" == "$CURRENT_VERSION" ]]; then
  REBUILD=true
fi

emit() {
  printf 'version=%s\n' "$VERSION"
  printf 'build_id=%s\n' "$BUILD_ID"
  printf 'deb_url=%s\n' "$DEB_URL"
  printf 'is_new=%s\n' "$IS_NEW"
  printf 'rebuild=%s\n' "$REBUILD"
}

emit
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  emit >>"$GITHUB_OUTPUT"
fi
printf '%s\n' "$VERSION"
