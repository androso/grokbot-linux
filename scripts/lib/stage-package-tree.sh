#!/usr/bin/env bash
# Install the grokbot-linux payload into DESTDIR. Used by rpm, deb, and pacman builds.
set -euo pipefail
unset CDPATH

PREFIX="${PREFIX:-/usr}"
DESTDIR="${DESTDIR:?error: DESTDIR is required}"
PAYLOAD_DIR="${PAYLOAD_DIR:?error: PAYLOAD_DIR is required}"
PACKAGE_WITH_UPDATER="${PACKAGE_WITH_UPDATER:-1}"
SOURCES_DIR="${GROKBOT_PACKAGING_SOURCES:-}"
DATADIR="${PREFIX}/share"
BINDIR="${PREFIX}/bin"
APPDIR="${DATADIR}/grok-bot"
ICONDIR="${DATADIR}/icons/hicolor/256x256/apps"
APPLICATIONS_DIR="${DATADIR}/applications"
LICENSE_DIR="${LICENSE_DIR:-${DATADIR}/licenses/grokbot-linux}"
LICENSE_NAME="${LICENSE_NAME:-LICENSE}"
USERUNIT_DIR="${USERUNIT_DIR:-${PREFIX}/lib/systemd/user}"
POLKIT_DIR="${DATADIR}/polkit-1/actions"

source_file() {
  local name="$1"
  local override="$2"
  if [[ -n "$override" && -f "$override" ]]; then
    printf '%s\n' "$override"
    return
  fi
  if [[ -n "$SOURCES_DIR" && -f "${SOURCES_DIR}/${name}" ]]; then
    printf '%s\n' "${SOURCES_DIR}/${name}"
    return
  fi
  echo "error: missing packaging file: ${name}" >&2
  exit 1
}

LAUNCHER_FILE="$(source_file launcher.sh "${LAUNCHER_SRC:-}")"
VERSION_FILE="$(source_file VERSION "${VERSION_SRC:-}")"
BUILD_ID_FILE="$(source_file BUILD_ID "${BUILD_ID_SRC:-}")"
DESKTOP_FILE="$(source_file grok-bot.desktop "${DESKTOP_SRC:-}")"
SAND_DESKTOP_FILE="$(source_file sand.desktop "${SAND_DESKTOP_SRC:-}")"
LICENSE_FILE="$(source_file PAYLOAD_LICENSE "${LICENSE_SRC:-}")"

if [[ "$PACKAGE_WITH_UPDATER" == "1" ]]; then
  UPDATE_MANAGER_FILE="$(source_file update-manager.sh "${UPDATE_MANAGER_SRC:-}")"
  USER_UNIT_FILE="$(source_file grokbot-update-manager.service "${USER_UNIT_SRC:-}")"
  USER_SERVICE_FILE="$(source_file grokbot-update-manager-user-service.sh "${USER_SERVICE_SRC:-}")"
  POLKIT_FILE="$(source_file org.grokbot.linux.update.policy "${POLKIT_SRC:-}")"
  UPDATE_BUILDER_TAR="$(source_file update-builder.tar.gz "${UPDATE_BUILDER_TAR:-}")"
fi

if [[ ! -d "$PAYLOAD_DIR" ]]; then
  echo "error: payload directory missing: ${PAYLOAD_DIR}" >&2
  exit 1
fi

install -dm755 "${DESTDIR}${APPDIR}" \
  "${DESTDIR}${BINDIR}" \
  "${DESTDIR}${APPLICATIONS_DIR}" \
  "${DESTDIR}${ICONDIR}" \
  "${DESTDIR}${LICENSE_DIR}"

cp -a "${PAYLOAD_DIR}/." "${DESTDIR}${APPDIR}/"
install -m755 "$LAUNCHER_FILE" "${DESTDIR}${APPDIR}/grok-bot"
rm -f "${DESTDIR}${APPDIR}/grok-bot.desktop" "${DESTDIR}${APPDIR}/sand.desktop"
ln -sfn grok-bot "${DESTDIR}${APPDIR}/sand"
install -m644 "$VERSION_FILE" "${DESTDIR}${APPDIR}/VERSION"
install -m644 "$BUILD_ID_FILE" "${DESTDIR}${APPDIR}/BUILD_ID"

if [[ ! -x "${DESTDIR}${APPDIR}/grok-bot.bin" ]]; then
  echo "error: grok-bot.bin missing from tarball" >&2
  exit 1
fi

ln -sfn ../share/grok-bot/grok-bot "${DESTDIR}${BINDIR}/grok-bot"
ln -sfn grok-bot "${DESTDIR}${BINDIR}/sand"
ln -sfn grok-bot "${DESTDIR}${BINDIR}/grokbot"

if [[ "$PACKAGE_WITH_UPDATER" == "1" ]]; then
  install -m755 "$UPDATE_MANAGER_FILE" "${DESTDIR}${BINDIR}/grokbot-update-manager"
  install -dm755 "${DESTDIR}${USERUNIT_DIR}" "${DESTDIR}${POLKIT_DIR}"
  install -m644 "$USER_UNIT_FILE" "${DESTDIR}${USERUNIT_DIR}/grokbot-update-manager.service"
  install -m644 "$POLKIT_FILE" "${DESTDIR}${POLKIT_DIR}/org.grokbot.linux.update.policy"
  tar -C "${DESTDIR}${APPDIR}" -xzf "$UPDATE_BUILDER_TAR"
  install -m755 "$USER_SERVICE_FILE" \
    "${DESTDIR}${APPDIR}/update-builder/packaging/grokbot-update-manager-user-service.sh"
fi

install -m644 "$DESKTOP_FILE" "${DESTDIR}${APPLICATIONS_DIR}/grok-bot.desktop"
if [[ "$PACKAGE_WITH_UPDATER" == "1" ]]; then
  cat >>"${DESTDIR}${APPLICATIONS_DIR}/grok-bot.desktop" <<'EOF'
Actions=CheckForUpdates;

[Desktop Action CheckForUpdates]
Name=Check for updates
Exec=/usr/bin/grokbot-update-manager check-now
EOF
fi
install -m644 "$SAND_DESKTOP_FILE" "${DESTDIR}${APPLICATIONS_DIR}/sand.desktop"

if command -v desktop-file-validate >/dev/null 2>&1; then
  desktop-file-validate "${DESTDIR}${APPLICATIONS_DIR}/grok-bot.desktop"
  desktop-file-validate "${DESTDIR}${APPLICATIONS_DIR}/sand.desktop"
fi
if command -v desktop-file-install >/dev/null 2>&1; then
  desktop-file-install --dir="${DESTDIR}${APPLICATIONS_DIR}" \
    "${DESTDIR}${APPLICATIONS_DIR}/grok-bot.desktop" \
    "${DESTDIR}${APPLICATIONS_DIR}/sand.desktop"
fi

if [[ -f "${PAYLOAD_DIR}/grok-bot.png" ]]; then
  install -m644 "${PAYLOAD_DIR}/grok-bot.png" "${DESTDIR}${ICONDIR}/grok-bot.png"
fi

install -m644 "$LICENSE_FILE" "${DESTDIR}${LICENSE_DIR}/${LICENSE_NAME}"

if [[ -f "${DESTDIR}${APPDIR}/chrome-sandbox" ]]; then
  chmod 4755 "${DESTDIR}${APPDIR}/chrome-sandbox"
fi
