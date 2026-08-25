#!/usr/bin/env bash
# Build a Debian package of the low-RAM Grok Bot tarball into dist/.
set -euo pipefail
unset CDPATH

REPO_ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
# shellcheck disable=SC1091
source "${REPO_ROOT}/scripts/lib/package-common.sh"

package_need tar
package_need dpkg-deb
package_resolve_version "$@"
package_ensure_tarball

WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/grokbot-deb.XXXXXX")"
cleanup() { rm -rf "$WORKDIR"; }
trap cleanup EXIT

SOURCES_DIR="${WORKDIR}/sources"
package_prepare_sources_dir "$SOURCES_DIR"

PAYLOAD_PARENT="${WORKDIR}/payload"
mkdir -p "$PAYLOAD_PARENT"
tar -xzf "$TARBALL" -C "$PAYLOAD_PARENT"
PAYLOAD_DIR="${PAYLOAD_PARENT}/Grok_Bot_${VER}_linux_x64"
if [[ ! -d "$PAYLOAD_DIR" ]]; then
  echo "error: tarball did not contain Grok_Bot_${VER}_linux_x64" >&2
  exit 1
fi

ROOT="${WORKDIR}/root"
mkdir -p "$ROOT"
export DESTDIR="$ROOT"
export PREFIX=/usr
export PACKAGE_WITH_UPDATER
export PAYLOAD_DIR
export GROKBOT_PACKAGING_SOURCES="$SOURCES_DIR"
export USERUNIT_DIR=/usr/lib/systemd/user
export LICENSE_DIR=/usr/share/doc/grokbot-linux
export LICENSE_NAME=copyright
bash "${SOURCES_DIR}/stage-package-tree.sh"

mkdir -p "${ROOT}/DEBIAN"

UPDATER_DEPENDS=""
if [[ "$PACKAGE_WITH_UPDATER" == "1" ]]; then
  UPDATER_DEPENDS=", curl, python3, dpkg-dev, fakeroot, pkexec, desktop-file-utils, xz-utils, tar, libnotify-bin, polkitd | policykit-1"
fi

INSTALLED_SIZE="$(du -sk "$ROOT" | awk '{print $1}')"

cat >"${ROOT}/DEBIAN/control" <<EOF
Package: grokbot-linux
Version: ${VER}-${PACKAGE_RELEASE}
Section: utils
Priority: optional
Architecture: amd64
Maintainer: grokbot-linux <noreply@localhost>
Homepage: https://github.com/androso/grokbot-linux
Installed-Size: ${INSTALLED_SIZE}
Provides: grok-bot, grokbot
Conflicts: grok-bot
Depends: ca-certificates,
  libasound2 | libasound2t64,
  libatk-bridge2.0-0 | libatk-bridge2.0-0t64,
  libatk1.0-0 | libatk1.0-0t64,
  libatspi2.0-0 | libatspi2.0-0t64,
  libc6,
  libcairo2,
  libcups2 | libcups2t64,
  libdbus-1-3,
  libdrm2,
  libexpat1,
  libgbm1,
  libgtk-3-0 | libgtk-3-0t64,
  libnspr4,
  libnss3,
  libpango-1.0-0,
  libpulse0,
  libx11-6,
  libx11-xcb1,
  libxcb1,
  libxcomposite1,
  libxdamage1,
  libxext6,
  libxfixes3,
  libxkbcommon0,
  libxrandr2,
  libsecret-1-0,
  libnotify4,
  libuuid1,
  libwayland-client0,
  libxss1,
  libxtst6,
  libatomic1,
  libvulkan1,
  xdg-utils,
  hicolor-icon-theme${UPDATER_DEPENDS}
Description: Grok Bot desktop agent (unofficial Linux port)
 Unofficial Linux port of Cursor's unpublished linux-x64 Grok Bot.
 Not affiliated with Cursor or xAI. Grok Bot remains proprietary.
 This package wraps the upstream .deb with a low-RAM launcher.
EOF

cat >"${ROOT}/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e
/bin/touch --no-create /usr/share/icons/hicolor >/dev/null 2>&1 || true
gtk-update-icon-cache /usr/share/icons/hicolor >/dev/null 2>&1 || true
update-desktop-database -q /usr/share/applications >/dev/null 2>&1 || true
SERVICE_HELPER=/usr/share/grok-bot/update-builder/packaging/grokbot-update-manager-user-service.sh
if [ -f "$SERVICE_HELPER" ]; then
  # shellcheck disable=SC1090
  . "$SERVICE_HELPER"
  case "$1" in
    configure)
      if [ -z "${2:-}" ]; then
        grokbot_ensure_user_service_running || true
      else
        grokbot_start_enabled_user_service || true
      fi
      ;;
  esac
fi
exit 0
EOF

cat >"${ROOT}/DEBIAN/prerm" <<'EOF'
#!/bin/sh
set -e
SERVICE_HELPER=/usr/share/grok-bot/update-builder/packaging/grokbot-update-manager-user-service.sh
if [ -f "$SERVICE_HELPER" ]; then
  # shellcheck disable=SC1090
  . "$SERVICE_HELPER"
  case "$1" in
    remove)
      grokbot_cleanup_user_service stop || true
      grokbot_cleanup_user_service disable || true
      ;;
  esac
fi
exit 0
EOF

cat >"${ROOT}/DEBIAN/postrm" <<'EOF'
#!/bin/sh
set -e
/bin/touch --no-create /usr/share/icons/hicolor >/dev/null 2>&1 || true
gtk-update-icon-cache /usr/share/icons/hicolor >/dev/null 2>&1 || true
update-desktop-database -q /usr/share/applications >/dev/null 2>&1 || true
SERVICE_HELPER=/usr/share/grok-bot/update-builder/packaging/grokbot-update-manager-user-service.sh
if [ -f "$SERVICE_HELPER" ]; then
  # shellcheck disable=SC1090
  . "$SERVICE_HELPER"
  grokbot_reload_user_managers || true
fi
exit 0
EOF

chmod 755 "${ROOT}/DEBIAN/postinst" "${ROOT}/DEBIAN/prerm" "${ROOT}/DEBIAN/postrm"

mkdir -p "$DIST_DIR"
DEB_PATH="${DIST_DIR}/grokbot-linux_${VER}-${PACKAGE_RELEASE}_amd64.deb"
echo "dpkg-deb grokbot-linux ${VER} from ${TARBALL}" >&2
if command -v fakeroot >/dev/null 2>&1; then
  fakeroot dpkg-deb --root-owner-group -Zxz --build "$ROOT" "$DEB_PATH" >&2
else
  dpkg-deb --root-owner-group -Zxz --build "$ROOT" "$DEB_PATH" >&2
fi

if [[ ! -f "$DEB_PATH" ]]; then
  echo "error: dpkg-deb produced no package at ${DEB_PATH}" >&2
  exit 1
fi
printf '%s\n' "$DEB_PATH"
