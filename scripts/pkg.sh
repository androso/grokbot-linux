#!/usr/bin/env bash
# Build an Arch pacman package of the low-RAM Grok Bot tarball into dist/.
set -euo pipefail
unset CDPATH

REPO_ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
# shellcheck disable=SC1091
source "${REPO_ROOT}/scripts/lib/native-package.sh"

need() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "error: missing required command: $1" >&2
    exit 1
  }
}

need tar
grokbot_require_amd64

PACKAGE_WITH_UPDATER="${PACKAGE_WITH_UPDATER:-1}"
DIST_DIR="${GROKBOT_DIST_DIR:-${REPO_ROOT}/dist}"
WORK_ROOT="${GROKBOT_PKGBUILD_DIR:-${REPO_ROOT}/.pkgbuild}"

grokbot_resolve_version_build_id "$@"
VER="$GROKBOT_VER"
BUILD_ID="$GROKBOT_BUILD_ID"
RELEASE="$(grokbot_native_release)"
PKGVER="${VER}-${RELEASE}"

TARBALL="$(grokbot_ensure_tarball "$VER" "$BUILD_ID")"

rm -rf "$WORK_ROOT"
STAGE="${WORK_ROOT}/pkg"
mkdir -p "$STAGE"
grokbot_stage_native "$STAGE" "$TARBALL" "$VER" "$BUILD_ID" "$PACKAGE_WITH_UPDATER"

install -m644 "${REPO_ROOT}/packaging/arch/grokbot-linux.install" "${STAGE}/.INSTALL"

SIZE="$(du -sb "${STAGE}/usr" | awk '{print $1}')"
BUILD_DATE="$(date +%s)"

RUNTIME_DEPENDS=(
  alsa-lib
  at-spi2-core
  ca-certificates
  cairo
  dbus
  desktop-file-utils
  expat
  gcc-libs
  gtk3
  hicolor-icon-theme
  libcups
  libdrm
  libglvnd
  libnotify
  libpulse
  libsecret
  libx11
  libxcb
  libxcomposite
  libxdamage
  libxext
  libxfixes
  libxkbcommon
  libxrandr
  libxss
  libxtst
  mesa
  nspr
  nss
  pango
  util-linux-libs
  vulkan-icd-loader
  wayland
  xdg-utils
)
UPDATER_DEPENDS=(
  binutils
  curl
  dpkg
  polkit
  python
  tar
  xz
  zstd
)

{
  cat <<EOF
pkgname = grokbot-linux
pkgbase = grokbot-linux
pkgver = ${PKGVER}
pkgdesc = Grok Bot desktop agent (unofficial Linux port)
url = https://github.com/androso/grokbot-linux
builddate = ${BUILD_DATE}
packager = grokbot-linux <noreply@localhost>
size = ${SIZE}
arch = x86_64
license = custom:proprietary
conflict = grok-bot
provides = grok-bot
provides = grokbot
EOF
  for dep in "${RUNTIME_DEPENDS[@]}"; do
    printf 'depend = %s\n' "$dep"
  done
  if [[ "$PACKAGE_WITH_UPDATER" == "1" ]]; then
    for dep in "${UPDATER_DEPENDS[@]}"; do
      printf 'depend = %s\n' "$dep"
    done
  fi
} >"${STAGE}/.PKGINFO"

mkdir -p "$DIST_DIR"
if tar --help 2>&1 | grep -q -- '--zstd' || command -v zstd >/dev/null 2>&1; then
  OUT="${DIST_DIR}/grokbot-linux-${PKGVER}-x86_64.pkg.tar.zst"
  COMPRESS=(--zstd)
  if ! tar --help 2>&1 | grep -q -- '--zstd'; then
    COMPRESS=(-I zstd)
  fi
else
  need xz
  OUT="${DIST_DIR}/grokbot-linux-${PKGVER}-x86_64.pkg.tar.xz"
  COMPRESS=(-J)
fi

echo "pacman package grokbot-linux ${PKGVER} from ${TARBALL}" >&2
# .PKGINFO must be the first member. Force root ownership like a real package.
# Preserve 4755 on chrome-sandbox; only rewrite ownership.
tar --numeric-owner --owner=0 --group=0 \
  "${COMPRESS[@]}" -cf "$OUT" -C "$STAGE" .PKGINFO .INSTALL usr

if [[ ! -f "$OUT" ]]; then
  echo "error: arch package missing: ${OUT}" >&2
  exit 1
fi
printf '%s\n' "$OUT"
