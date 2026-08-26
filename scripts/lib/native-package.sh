# Shared helpers for native grokbot-linux packages (rpm, deb, pacman).
# Sourced by packaging scripts and the update manager. Not executable.

_GROKBOT_NATIVE_LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GROKBOT_REPO_ROOT="$(cd "${_GROKBOT_NATIVE_LIB}/../.." && pwd)"

# shellcheck disable=SC1091
if ! command -v detect_package_format >/dev/null 2>&1; then
  source "${_GROKBOT_NATIVE_LIB}/linux-target-detect.sh"
fi

GROKBOT_NATIVE_RELEASE="${GROKBOT_NATIVE_RELEASE:-3}"

grokbot_native_release() {
  printf '%s\n' "$GROKBOT_NATIVE_RELEASE"
}

grokbot_field() {
  printf '%s\n' "$1" | sed -n "s/^${2}=//p" | head -n1
}

grokbot_read_pin() {
  local path="$1" fallback="$2" value
  if [[ ! -f "$path" ]]; then
    printf '%s\n' "$fallback"
    return
  fi
  value="$(tr -d '[:space:]' <"$path")"
  printf '%s\n' "${value:-$fallback}"
}

grokbot_require_amd64() {
  local machine
  machine="$(uname -m)"
  if [[ "$machine" != "x86_64" && "$machine" != "amd64" ]]; then
    echo "error: native packages are x86_64 only (host is ${machine})" >&2
    return 1
  fi
}

grokbot_ensure_tarball() {
  local ver="$1" build_id="$2"
  local dist_dir tarball
  dist_dir="${GROKBOT_DIST_DIR:-${GROKBOT_REPO_ROOT}/dist}"
  tarball="${dist_dir}/Grok_Bot_${ver}_linux_x64.tar.gz"
  if [[ ! -f "$tarball" ]]; then
    echo "tarball missing; running port.sh ${ver} ${build_id}" >&2
    # port.sh prints the tarball path on stdout; discard it so this function
    # emits exactly one path (its own trailing printf) to the caller.
    bash "${GROKBOT_REPO_ROOT}/scripts/port.sh" "$ver" "$build_id" >/dev/null
  fi
  if [[ ! -f "$tarball" ]]; then
    echo "error: tarball missing: ${tarball}" >&2
    return 1
  fi
  printf '%s\n' "$tarball"
}

grokbot_resolve_version_build_id() {
  # Sets GROKBOT_VER and GROKBOT_BUILD_ID from args or repo pins / feed.
  local ver="" build_id=""
  if [[ "$#" -eq 0 ]]; then
    ver="$(grokbot_read_pin "${GROKBOT_REPO_ROOT}/VERSION" "")"
    build_id="$(grokbot_read_pin "${GROKBOT_REPO_ROOT}/BUILD_ID" "")"
    if [[ -z "$ver" || -z "$build_id" ]]; then
      local detect_out
      detect_out="$(bash "${GROKBOT_REPO_ROOT}/scripts/detect-version.sh")"
      ver="$(grokbot_field "$detect_out" version)"
      build_id="$(grokbot_field "$detect_out" build_id)"
    fi
  elif [[ "$#" -eq 2 ]]; then
    ver="$1"
    build_id="$2"
  else
    echo "usage: $0 [<x.y.z> <build_id>]" >&2
    return 2
  fi
  GROKBOT_VER="$ver"
  GROKBOT_BUILD_ID="$build_id"
}

grokbot_artifact_glob() {
  local format="${1:-$(detect_package_format)}"
  local dist_dir="${GROKBOT_DIST_DIR:-${GROKBOT_REPO_ROOT}/dist}"
  case "$format" in
    rpm) printf '%s\n' "${dist_dir}/grokbot-linux-*.rpm" ;;
    deb) printf '%s\n' "${dist_dir}/grokbot-linux_*.deb" ;;
    pacman) printf '%s\n' "${dist_dir}/grokbot-linux-*.pkg.tar.*" ;;
    *)
      echo "error: no native package glob for format ${format:-unknown}" >&2
      return 1
      ;;
  esac
}

grokbot_pack_update_builder() {
  local dest="$1"
  local ver="${2:-}"
  local build_id="${3:-}"
  local parent staging
  parent="$(mktemp -d "${TMPDIR:-/tmp}/grokbot-builder.XXXXXX")"
  staging="${parent}/update-builder"
  mkdir -p "${staging}/scripts/lib" "${staging}/packaging/debian" "${staging}/packaging/arch"
  if [[ -n "$ver" ]]; then
    printf '%s\n' "$ver" >"${staging}/VERSION"
  elif [[ -f "${GROKBOT_REPO_ROOT}/VERSION" ]]; then
    cp "${GROKBOT_REPO_ROOT}/VERSION" "${staging}/"
  fi
  if [[ -n "$build_id" ]]; then
    printf '%s\n' "$build_id" >"${staging}/BUILD_ID"
  elif [[ -f "${GROKBOT_REPO_ROOT}/BUILD_ID" ]]; then
    cp "${GROKBOT_REPO_ROOT}/BUILD_ID" "${staging}/"
  fi
  cp "${GROKBOT_REPO_ROOT}/scripts/"*.sh "${staging}/scripts/"
  cp "${GROKBOT_REPO_ROOT}/scripts/lib/"*.py "${GROKBOT_REPO_ROOT}/scripts/lib/"*.sh \
    "${staging}/scripts/lib/"
  cp "${GROKBOT_REPO_ROOT}/packaging/grokbot-linux.spec" \
    "${GROKBOT_REPO_ROOT}/packaging/grokbot-update-manager.service" \
    "${GROKBOT_REPO_ROOT}/packaging/grokbot-update-manager-user-service.sh" \
    "${GROKBOT_REPO_ROOT}/packaging/org.grokbot.linux.update.policy" \
    "${staging}/packaging/"
  if [[ -d "${GROKBOT_REPO_ROOT}/packaging/debian" ]]; then
    cp -a "${GROKBOT_REPO_ROOT}/packaging/debian/." "${staging}/packaging/debian/"
  fi
  if [[ -d "${GROKBOT_REPO_ROOT}/packaging/arch" ]]; then
    cp -a "${GROKBOT_REPO_ROOT}/packaging/arch/." "${staging}/packaging/arch/"
  fi
  mkdir -p "$(dirname "$dest")"
  tar -C "$parent" -czf "$dest" update-builder
  rm -rf "$parent"
}

grokbot_write_desktop_files() {
  local applications="$1"
  local with_updater="${2:-1}"
  mkdir -p "$applications"
  cat >"${applications}/grok-bot-linux.desktop" <<'EOF'
[Desktop Entry]
Name=Grok Bot Linux
GenericName=Grok Bot Linux
Comment=Grok Bot desktop agent (low-RAM Linux port)
Exec=/usr/share/grok-bot-linux/grok-bot-linux %U
Icon=grok-bot-linux
Type=Application
Categories=Utility;
Terminal=false
StartupNotify=true
StartupWMClass=grok-bot
MimeType=x-scheme-handler/sand;x-scheme-handler/grokbot;
X-GNOME-UsesNotifications=true
EOF
  if [[ "$with_updater" == "1" ]]; then
    cat >>"${applications}/grok-bot-linux.desktop" <<'EOF'
Actions=CheckForUpdates;

[Desktop Action CheckForUpdates]
Name=Check for updates
Exec=/usr/bin/grokbot-update-manager check-now
EOF
  fi
  cat >"${applications}/sand.desktop" <<'EOF'
[Desktop Entry]
Name=Grok Bot Linux
Comment=Grok Bot desktop agent (low-RAM Linux port)
Exec=/usr/share/grok-bot-linux/grok-bot-linux %U
Icon=grok-bot-linux
Type=Application
NoDisplay=true
StartupNotify=true
StartupWMClass=grok-bot
X-GNOME-UsesNotifications=true
EOF
  if command -v desktop-file-validate >/dev/null 2>&1; then
    desktop-file-validate "${applications}/grok-bot-linux.desktop"
    desktop-file-validate "${applications}/sand.desktop"
  fi
}

grokbot_write_payload_license() {
  local dest="$1"
  mkdir -p "$(dirname "$dest")"
  cat >"$dest" <<'EOF'
Grok Bot is proprietary software of Cursor / xAI.
This package is an unofficial Linux repack of Cursor's linux-x64 .deb.
See terms at https://grok.com and inside resources/app.asar.
EOF
}

grokbot_stage_native() {
  local destdir="$1"
  local tarball="$2"
  local ver="$3"
  local build_id="$4"
  local with_updater="${5:-1}"
  local extract payload datadir bindir applications icons licenses
  local userunitdir polkitdir

  extract="$(mktemp -d "${TMPDIR:-/tmp}/grokbot-stage.XXXXXX")"

  tar -C "$extract" -xzf "$tarball"
  payload="${extract}/Grok_Bot_${ver}_linux_x64"
  if [[ ! -d "$payload" ]]; then
    payload="$(find "$extract" -mindepth 1 -maxdepth 1 -type d | head -n1)"
  fi
  if [[ ! -d "$payload" ]]; then
    echo "error: tarball has no payload directory" >&2
    rm -rf "$extract"
    return 1
  fi

  datadir="${destdir}/usr/share/grok-bot-linux"
  bindir="${destdir}/usr/bin"
  applications="${destdir}/usr/share/applications"
  icons="${destdir}/usr/share/icons/hicolor/256x256/apps"
  licenses="${destdir}/usr/share/licenses/grokbot-linux"
  userunitdir="${destdir}/usr/lib/systemd/user"
  polkitdir="${destdir}/usr/share/polkit-1/actions"

  mkdir -p "$datadir" "$bindir" "$applications" "$icons" "$licenses"
  cp -a "${payload}/." "$datadir/"
  install -m755 "${GROKBOT_REPO_ROOT}/scripts/launcher.sh" "${datadir}/grok-bot-linux"
  rm -f "${datadir}/grok-bot.desktop" "${datadir}/grok-bot-linux.desktop" "${datadir}/sand.desktop"
  rm -f "${datadir}/grok-bot"
  ln -sfn grok-bot-linux "${datadir}/sand"
  printf '%s\n' "$ver" >"${datadir}/VERSION"
  printf '%s\n' "$build_id" >"${datadir}/BUILD_ID"
  chmod 644 "${datadir}/VERSION" "${datadir}/BUILD_ID"

  if [[ ! -x "${datadir}/grok-bot.bin" ]]; then
    echo "error: grok-bot.bin missing from tarball" >&2
    rm -rf "$extract"
    return 1
  fi

  ln -sfn ../share/grok-bot-linux/grok-bot-linux "${bindir}/grok-bot-linux"
  ln -sfn grok-bot-linux "${bindir}/sand"

  if [[ "$with_updater" == "1" ]]; then
    local builder_tgz
    builder_tgz="${extract}/update-builder.tar.gz"
    grokbot_pack_update_builder "$builder_tgz" "$ver" "$build_id"
    tar -C "$datadir" -xzf "$builder_tgz"
    install -m755 "${GROKBOT_REPO_ROOT}/scripts/update-manager.sh" \
      "${bindir}/grokbot-update-manager"
    mkdir -p "$userunitdir" "$polkitdir"
    install -m644 "${GROKBOT_REPO_ROOT}/packaging/grokbot-update-manager.service" \
      "${userunitdir}/grokbot-update-manager.service"
    install -m644 "${GROKBOT_REPO_ROOT}/packaging/org.grokbot.linux.update.policy" \
      "${polkitdir}/org.grokbot.linux.update.policy"
    install -m755 "${GROKBOT_REPO_ROOT}/packaging/grokbot-update-manager-user-service.sh" \
      "${datadir}/update-builder/packaging/grokbot-update-manager-user-service.sh"
  fi

  grokbot_write_desktop_files "$applications" "$with_updater"

  if [[ -f "${payload}/grok-bot.png" ]]; then
    install -m644 "${payload}/grok-bot.png" "${icons}/grok-bot-linux.png"
  elif [[ -f "${datadir}/grok-bot.png" ]]; then
    install -m644 "${datadir}/grok-bot.png" "${icons}/grok-bot-linux.png"
  fi

  grokbot_write_payload_license "${licenses}/LICENSE"

  if [[ -f "${datadir}/chrome-sandbox" ]]; then
    chmod 4755 "${datadir}/chrome-sandbox"
  fi
  rm -rf "$extract"
}

grokbot_package_kind() {
  local path="$1"
  case "$path" in
    *.rpm) printf 'rpm\n' ;;
    *.deb) printf 'deb\n' ;;
    *.pkg.tar.zst | *.pkg.tar.xz | *.pkg.tar.gz) printf 'pkg\n' ;;
    *)
      echo "error: unsupported package type: ${path}" >&2
      return 1
      ;;
  esac
}

grokbot_pkginfo_field() {
  local path="$1" key="$2"
  if command -v pacman >/dev/null 2>&1; then
    local pacman_key="$key"
    case "$key" in
      pkgname) pacman_key=Name ;;
      pkgver) pacman_key=Version ;;
      arch) pacman_key=Architecture ;;
    esac
    local line
    line="$(pacman -Qp "$path" 2>/dev/null | sed -n "s/^${pacman_key}[[:space:]]*:[[:space:]]*//p" | head -n1)"
    if [[ -n "$line" ]]; then
      printf '%s\n' "$line"
      return 0
    fi
  fi
  tar -xOf "$path" .PKGINFO 2>/dev/null | sed -n "s/^${key} = //p" | head -n1
}

grokbot_package_name() {
  local path="$1" kind
  kind="$(grokbot_package_kind "$path")"
  case "$kind" in
    rpm) rpm -qp --qf '%{NAME}\n' "$path" ;;
    deb) dpkg-deb -f "$path" Package ;;
    pkg) grokbot_pkginfo_field "$path" pkgname ;;
  esac
}

grokbot_package_arch() {
  local path="$1" kind
  kind="$(grokbot_package_kind "$path")"
  case "$kind" in
    rpm) rpm -qp --qf '%{ARCH}\n' "$path" ;;
    deb) dpkg-deb -f "$path" Architecture ;;
    pkg) grokbot_pkginfo_field "$path" arch ;;
  esac
}

grokbot_validate_native_package() {
  local path="$1"
  local base name arch real home_dir allowed
  [[ "$path" == /* ]] || {
    echo "error: package path must be absolute" >&2
    return 1
  }
  [[ -f "$path" ]] || {
    echo "error: package is missing: ${path}" >&2
    return 1
  }
  base="$(basename "$path")"
  if [[ ! "$base" =~ ^grokbot-linux[-_][0-9][0-9A-Za-z._+-]*\.(rpm|deb)$ ]] &&
    [[ ! "$base" =~ ^grokbot-linux-[0-9][0-9A-Za-z._+-]*\.pkg\.tar\.(zst|xz|gz)$ ]]; then
    echo "error: refusing package name ${base}" >&2
    return 1
  fi
  name="$(grokbot_package_name "$path")"
  arch="$(grokbot_package_arch "$path")"
  [[ "$name" == "grokbot-linux" ]] || {
    echo "error: package name is ${name}, not grokbot-linux" >&2
    return 1
  }
  case "$arch" in
    x86_64 | amd64) ;;
    *)
      echo "error: package arch is ${arch}, not x86_64/amd64" >&2
      return 1
      ;;
  esac
  real="$(readlink -f "$path")"
  if [[ -n "${PKEXEC_UID:-}" ]]; then
    home_dir="$(getent passwd "$PKEXEC_UID" | cut -d: -f6 || true)"
    allowed="${home_dir}/.cache/grokbot-update-manager/"
    [[ -n "$home_dir" && "$real" == "$allowed"* ]] || {
      echo "error: package must live under ${allowed}" >&2
      return 1
    }
  fi
}

grokbot_deb_same_version_installed() {
  local path="$1" name version status
  name="$(dpkg-deb -f "$path" Package)"
  version="$(dpkg-deb -f "$path" Version)"
  status="$(dpkg-query -W -f '${Status}' "$name" 2>/dev/null || true)"
  [[ "$status" == *"install ok installed"* ]] || return 1
  [[ "$(dpkg-query -W -f '${Version}' "$name")" == "$version" ]]
}

grokbot_install_native_package() {
  local path="$1" kind nevra
  grokbot_validate_native_package "$path"
  kind="$(grokbot_package_kind "$path")"
  case "$kind" in
    rpm)
      if command -v dnf >/dev/null 2>&1; then
        nevra="$(rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' "$path")"
        if rpm -q "$nevra" >/dev/null 2>&1; then
          dnf reinstall -y "$path"
        else
          dnf install -y "$path"
        fi
      else
        rpm -Uvh --force "$path"
      fi
      ;;
    deb)
      if command -v apt-get >/dev/null 2>&1; then
        export DEBIAN_FRONTEND=noninteractive
        if grokbot_deb_same_version_installed "$path"; then
          apt-get install --reinstall -y --allow-downgrades "$path"
        else
          apt-get install -y --allow-downgrades "$path"
        fi
      else
        dpkg -i "$path"
      fi
      ;;
    pkg)
      pacman -U --noconfirm "$path"
      ;;
  esac
}

grokbot_installed_upstream_version() {
  local ver="" format
  format="$(detect_package_format 2>/dev/null || true)"
  case "$format" in
    rpm)
      if command -v rpm >/dev/null 2>&1 && rpm -q grokbot-linux >/dev/null 2>&1; then
        rpm -q --qf '%{VERSION}\n' grokbot-linux
        return
      fi
      ;;
    deb)
      if command -v dpkg-query >/dev/null 2>&1; then
        local status
        status="$(dpkg-query -W -f '${Status}' grokbot-linux 2>/dev/null || true)"
        if [[ "$status" == *"install ok installed"* ]]; then
          ver="$(dpkg-query -W -f '${Version}' grokbot-linux)"
          ver="${ver#*:}"
          printf '%s\n' "${ver%%-*}"
          return
        fi
      fi
      ;;
    pacman)
      if command -v pacman >/dev/null 2>&1 && pacman -Q grokbot-linux >/dev/null 2>&1; then
        ver="$(pacman -Q grokbot-linux | awk '{print $2}')"
        printf '%s\n' "${ver%-*}"
        return
      fi
      ;;
  esac
  if command -v rpm >/dev/null 2>&1 && rpm -q grokbot-linux >/dev/null 2>&1; then
    rpm -q --qf '%{VERSION}\n' grokbot-linux
    return
  fi
  if [[ -n "${GROKBOT_REPO_ROOT:-}" && -f "${GROKBOT_REPO_ROOT}/VERSION" ]]; then
    tr -d '[:space:]' <"${GROKBOT_REPO_ROOT}/VERSION"
    return
  fi
  printf 'unknown\n'
}

grokbot_native_build() {
  local format="${1:-$(detect_package_format)}"
  shift || true
  case "$format" in
    rpm) bash "${GROKBOT_REPO_ROOT}/scripts/rpm.sh" "$@" ;;
    deb) bash "${GROKBOT_REPO_ROOT}/scripts/deb.sh" "$@" ;;
    pacman) bash "${GROKBOT_REPO_ROOT}/scripts/pkg.sh" "$@" ;;
    *)
      echo "error: no native packager for format ${format:-unknown}" >&2
      return 1
      ;;
  esac
}
