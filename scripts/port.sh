#!/usr/bin/env bash
# Download Cursor's linux-x64 Grok Bot .deb, slim it, wrap it, emit a tarball.
set -euo pipefail
unset CDPATH

REPO_ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"

need() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "error: missing required command: $1" >&2
    exit 1
  }
}

need curl
need tar
if ! command -v dpkg-deb >/dev/null 2>&1; then
  need ar
fi
if ! tar --help 2>/dev/null | grep -q -- '-J'; then
  command -v xz >/dev/null 2>&1 || {
    echo "error: need xz or tar -J to extract .deb data" >&2
    exit 1
  }
fi

field() {
  printf '%s\n' "$1" | sed -n "s/^${2}=//p" | head -n1
}

DEB_URL=""
if [[ "$#" -eq 0 ]]; then
  DETECT_OUT="$(bash "${REPO_ROOT}/scripts/detect-version.sh")"
  VER="$(field "$DETECT_OUT" version)"
  BUILD_ID="$(field "$DETECT_OUT" build_id)"
  DEB_URL="$(field "$DETECT_OUT" deb_url)"
elif [[ "$#" -eq 2 || "$#" -eq 3 ]]; then
  VER="$1"
  BUILD_ID="$2"
  DEB_URL="${3:-${GROKBOT_DEB_URL:-}}"
else
  echo "usage: $0 [<x.y.z> <build_id> [deb_url]]" >&2
  exit 2
fi

if [[ ! "$VER" =~ ^[0-9]+\.[0-9]+\.[0-9]+([.-].*)?$ ]]; then
  echo "error: invalid version: ${VER}" >&2
  exit 1
fi
if [[ ! "$BUILD_ID" =~ ^[0-9a-f]{40}$ ]]; then
  echo "error: invalid build_id: ${BUILD_ID}" >&2
  exit 1
fi

if [[ -z "$DEB_URL" ]]; then
  DEB_URL="https://downloads.cursor.com/grokbot/stable/${BUILD_ID}/linux/x64/Grok_Bot_${VER}.deb"
fi
STAGE_NAME="Grok_Bot_${VER}_linux_x64"

WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/grokbot-port.XXXXXX")"
cleanup() {
  if [[ "${GROKBOT_KEEP_WORKDIR:-}" == "1" ]]; then
    echo "keeping workdir ${WORKDIR}" >&2
    return
  fi
  rm -rf "$WORKDIR"
}
trap cleanup EXIT

echo "downloading ${DEB_URL}" >&2
DEB_PATH="${WORKDIR}/Grok_Bot_${VER}.deb"
curl --fail --location --retry 3 --retry-all-errors --max-time 600 \
  --output "$DEB_PATH" "$DEB_URL"

if command -v dpkg-deb >/dev/null 2>&1; then
  PKG_NAME="$(dpkg-deb -f "$DEB_PATH" Package)"
  PKG_VER="$(dpkg-deb -f "$DEB_PATH" Version)"
  PKG_ARCH="$(dpkg-deb -f "$DEB_PATH" Architecture)"
  case "$PKG_NAME" in
    grok-bot | sand) ;;
    *)
      echo "error: expected Package grok-bot or sand, got '${PKG_NAME}'" >&2
      exit 1
      ;;
  esac
  if [[ "$PKG_VER" != "$VER" ]]; then
    echo "error: .deb Version '${PKG_VER}' != '${VER}'" >&2
    exit 1
  fi
  if [[ "$PKG_ARCH" != "amd64" ]]; then
    echo "error: expected amd64, got '${PKG_ARCH}'" >&2
    exit 1
  fi
fi

EXTRACT="${WORKDIR}/extract"
mkdir -p "$EXTRACT"

extract_deb() {
  if command -v dpkg-deb >/dev/null 2>&1; then
    dpkg-deb -x "$DEB_PATH" "$EXTRACT"
    return
  fi
  local ardir="${WORKDIR}/ar"
  mkdir -p "$ardir"
  (
    cd "$ardir"
    ar x "$DEB_PATH"
  )
  local control
  control="$(find "$ardir" -maxdepth 1 -name 'control.tar.*' | head -n1)"
  if [[ -z "$control" ]]; then
    echo "error: not a .deb (missing control.tar.*)" >&2
    exit 1
  fi
  local data
  data="$(find "$ardir" -maxdepth 1 -name 'data.tar.*' | head -n1)"
  if [[ -z "$data" ]]; then
    echo "error: not a .deb (missing data.tar.*)" >&2
    exit 1
  fi
  case "$data" in
    *.tar.xz) tar -C "$EXTRACT" -xJf "$data" ;;
    *.tar.gz) tar -C "$EXTRACT" -xzf "$data" ;;
    *.tar.zst) tar -C "$EXTRACT" --zstd -xf "$data" ;;
    *.tar.bz2) tar -C "$EXTRACT" -xjf "$data" ;;
    *) tar -C "$EXTRACT" -xf "$data" ;;
  esac
}

extract_deb

PAYLOAD=""
if [[ -d "${EXTRACT}/opt/Grok Bot" ]]; then
  PAYLOAD="${EXTRACT}/opt/Grok Bot"
elif [[ -d "${EXTRACT}/opt/sand" ]]; then
  PAYLOAD="${EXTRACT}/opt/sand"
else
  echo "error: expected opt/Grok Bot or opt/sand in .deb" >&2
  exit 1
fi

STAGE="${WORKDIR}/${STAGE_NAME}"
mkdir -p "$STAGE"
cp -a "${PAYLOAD}/." "$STAGE/"

cd "$STAGE" >/dev/null

if [[ -f sand && ! -f grok-bot ]]; then
  mv sand grok-bot
fi
if [[ ! -f grok-bot ]]; then
  echo "error: staged tree has no grok-bot (or sand) binary" >&2
  exit 1
fi

mv grok-bot grok-bot.bin
if [[ "$(head -c 4 grok-bot.bin)" != $'\x7fELF' ]]; then
  echo "error: grok-bot.bin is not ELF (refusing to pack a non-Linux binary)" >&2
  exit 1
fi
cp "${REPO_ROOT}/scripts/launcher.sh" grok-bot-linux
chmod 755 grok-bot-linux grok-bot.bin
ln -sf grok-bot-linux sand

if [[ -d locales ]]; then
  if [[ -f locales/en-US.pak ]]; then
    find locales -type f ! -name 'en-US.pak' -delete
  elif [[ -f locales/en-GB.pak ]]; then
    find locales -type f ! -name 'en-GB.pak' -delete
  else
    echo "warning: no en-US.pak or en-GB.pak; leaving locales untouched" >&2
  fi
fi

# Electron 42 still posix_spawns chrome_crashpad_handler during init even with
# --disable-crash-reporter/--disable-breakpad. Deleting the binary FATALs:
# spawn_subprocess.cc "No such file or directory". Keep the handler; the
# launcher flags still disable the reporter so it should not stay resident.
# Do not strip Electron. Do not delete icudtl.dat, snapshots, paks, .so, .node,
# vk_swiftshader*, or resources/app.asar{,.unpacked}.

if [[ -f chrome-sandbox ]]; then
  chmod 4755 chrome-sandbox
fi

mapfile -t KEEP_EXEC < <(find . -type f -perm -111 -print)
find . -type d -exec chmod 755 {} +
find . -type f -exec chmod 644 {} +
for path in "${KEEP_EXEC[@]}"; do
  chmod a+x "$path" || true
done
chmod 755 grok-bot-linux grok-bot.bin
chmod 755 sand 2>/dev/null || true
find . -name '*.so' -type f -exec chmod a+x {} +
find . -name '*.node' -type f -exec chmod a+x {} +
if [[ -f chrome-sandbox ]]; then
  chmod 4755 chrome-sandbox
fi
if [[ -f chrome_crashpad_handler ]]; then
  chmod 755 chrome_crashpad_handler
fi

cat >grok-bot-linux.desktop <<'EOF'
[Desktop Entry]
Name=Grok Bot Linux
Comment=Grok Bot desktop agent (low-RAM Linux port)
Exec=grok-bot-linux %U
Icon=grok-bot-linux
Type=Application
Categories=Utility;
Terminal=false
StartupNotify=true
StartupWMClass=grok-bot
MimeType=x-scheme-handler/sand;x-scheme-handler/grokbot;
X-GNOME-UsesNotifications=true
EOF

# package.json name is "sand". Electron falls back to sand.desktop when
# CHROME_DESKTOP is unset. Hidden so it does not duplicate the menu entry.
cat >sand.desktop <<'EOF'
[Desktop Entry]
Name=Grok Bot Linux
Comment=Grok Bot desktop agent (low-RAM Linux port)
Exec=grok-bot-linux %U
Icon=grok-bot-linux
Type=Application
NoDisplay=true
StartupNotify=true
StartupWMClass=grok-bot
X-GNOME-UsesNotifications=true
EOF

copy_icon() {
  local candidates=(
    "${EXTRACT}/usr/share/icons/hicolor/256x256/apps/grok-bot.png"
    "${EXTRACT}/usr/share/icons/hicolor/1024x1024/apps/grok-bot.png"
    "${EXTRACT}/usr/share/icons/hicolor/256x256/apps/sand.png"
    "${EXTRACT}/usr/share/icons/hicolor/1024x1024/apps/sand.png"
  )
  local src
  for src in "${candidates[@]}"; do
    if [[ -f "$src" ]]; then
      cp "$src" "${STAGE}/grok-bot.png"
      return
    fi
  done
}
copy_icon

bash "${REPO_ROOT}/scripts/lib/inject-presence.sh" "$STAGE"

DIST_DIR="${GROKBOT_DIST_DIR:-${REPO_ROOT}/dist}"
mkdir -p "$DIST_DIR"
TARBALL="${DIST_DIR}/${STAGE_NAME}.tar.gz"
tar -czf "$TARBALL" -C "$WORKDIR" "$STAGE_NAME"

if [[ ! -f "$TARBALL" ]]; then
  echo "error: tarball missing: ${TARBALL}" >&2
  exit 1
fi

printf '%s\n' "$TARBALL"
