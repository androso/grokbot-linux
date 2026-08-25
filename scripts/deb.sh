#!/usr/bin/env bash
# Build a Debian/Ubuntu .deb of the low-RAM Grok Bot tarball into dist/.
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
need dpkg-deb
grokbot_require_amd64

PACKAGE_WITH_UPDATER="${PACKAGE_WITH_UPDATER:-1}"
DIST_DIR="${GROKBOT_DIST_DIR:-${REPO_ROOT}/dist}"
WORK_ROOT="${GROKBOT_DEBBUILD_DIR:-${REPO_ROOT}/.debbuild}"

grokbot_resolve_version_build_id "$@"
VER="$GROKBOT_VER"
BUILD_ID="$GROKBOT_BUILD_ID"
RELEASE="$(grokbot_native_release)"
DEB_VERSION="${VER}-${RELEASE}"

TARBALL="$(grokbot_ensure_tarball "$VER" "$BUILD_ID")"

rm -rf "$WORK_ROOT"
STAGE="${WORK_ROOT}/grokbot-linux"
mkdir -p "$STAGE"
grokbot_stage_native "$STAGE" "$TARBALL" "$VER" "$BUILD_ID" "$PACKAGE_WITH_UPDATER"

DOC_DIR="${STAGE}/usr/share/doc/grokbot-linux"
mkdir -p "$DOC_DIR"
install -m644 "${REPO_ROOT}/packaging/debian/copyright" "${DOC_DIR}/copyright"

INSTALLED_SIZE="$(du -sk "${STAGE}/usr" | awk '{print $1}')"

RUNTIME_DEPS="libasound2 | libasound2t64, libatk-bridge2.0-0 | libatk-bridge2.0-0t64, libatk1.0-0 | libatk1.0-0t64, libatspi2.0-0 | libatspi2.0-0t64, libcairo2, libcups2 | libcups2t64, libdbus-1-3, desktop-file-utils, libdrm2, libexpat1, libgbm1, libgtk-3-0 | libgtk-3-0t64, libnspr4, libnss3, libpango-1.0-0 | libpango-1.0-0t64, libx11-6, libxcb1, libxcomposite1, libxdamage1, libxext6, libxfixes3, libxkbcommon0, libxrandr2, libxss1, libxtst6, libnotify4, libsecret-1-0, libuuid1 | libuuid1t64, libwayland-client0, libegl1, libgl1, libpulse0, libatomic1, libvulkan1, hicolor-icon-theme, ca-certificates, xdg-utils"
UPDATER_DEPS="curl, dpkg, pkexec, polkitd | policykit-1, python3, tar, xz-utils, binutils, libnotify-bin"
if [[ "$PACKAGE_WITH_UPDATER" == "1" ]]; then
  DEPENDS="${RUNTIME_DEPS}, ${UPDATER_DEPS}"
  EXTRA_DESC=$' .\n Local updates check Cursor\'s feeds, rebuild this .deb, and wait for the app to exit before apt install.'
else
  DEPENDS="$RUNTIME_DEPS"
  EXTRA_DESC=$' .\n This package was built without grokbot-update-manager. Update from a trusted checkout with make update-native.'
fi

mkdir -p "${STAGE}/DEBIAN"
cat >"${STAGE}/DEBIAN/control" <<EOF
Package: grokbot-linux
Version: ${DEB_VERSION}
Section: utils
Priority: optional
Architecture: amd64
Maintainer: grokbot-linux <noreply@localhost>
Homepage: https://github.com/androso/grokbot-linux
Installed-Size: ${INSTALLED_SIZE}
Depends: ${DEPENDS}
Provides: grok-bot-linux
Conflicts: grok-bot
Description: Grok Bot desktop agent (unofficial Linux port)
 Unofficial Grok Bot Linux port. Debian/Ubuntu package of Cursor's unpublished
 linux-x64 Grok Bot. Not affiliated with Cursor or xAI. Grok Bot remains
 proprietary; this package only wraps the upstream .deb.
 .
 Installs the slimmed Electron tree under /usr/share/grok-bot-linux and a launcher
 that injects RAM flags plus --no-sandbox. Computer view needs --no-sandbox
 because of an upstream <webview> shared-memory crash
 (FATAL:platform_shared_memory_region_posix.cc).
${EXTRA_DESC}
EOF

install -m755 "${REPO_ROOT}/packaging/debian/postinst" "${STAGE}/DEBIAN/postinst"
install -m755 "${REPO_ROOT}/packaging/debian/prerm" "${STAGE}/DEBIAN/prerm"
install -m755 "${REPO_ROOT}/packaging/debian/postrm" "${STAGE}/DEBIAN/postrm"

(
  cd "$STAGE"
  find usr -type f -print0 | sort -z | xargs -0 md5sum
) >"${STAGE}/DEBIAN/md5sums"

mkdir -p "$DIST_DIR"
OUT="${DIST_DIR}/grokbot-linux_${DEB_VERSION}_amd64.deb"
echo "dpkg-deb grokbot-linux ${DEB_VERSION} from ${TARBALL}" >&2
if dpkg-deb --help 2>&1 | grep -q -- '--root-owner-group'; then
  dpkg-deb --root-owner-group --build "$STAGE" "$OUT"
else
  need fakeroot
  fakeroot dpkg-deb --build "$STAGE" "$OUT"
fi

if [[ ! -f "$OUT" ]]; then
  echo "error: dpkg-deb produced no package: ${OUT}" >&2
  exit 1
fi
if ! dpkg-deb -I "$OUT" >/dev/null; then
  echo "error: wrote an unreadable package: ${OUT}" >&2
  exit 1
fi
printf '%s\n' "$OUT"
