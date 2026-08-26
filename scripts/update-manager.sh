#!/usr/bin/env bash
# Local Grok Bot update manager. Mirrors the Codex native-update command set.
set -euo pipefail
unset CDPATH

SELF="$(readlink -f "$0")"
HERE="$(cd "$(dirname "$SELF")" && pwd)"

if [[ -d /usr/share/grok-bot-linux/update-builder/scripts ]]; then
  BUILDER_ROOT="/usr/share/grok-bot-linux/update-builder"
elif [[ -f "${HERE}/detect-version.sh" ]]; then
  BUILDER_ROOT="$(cd "${HERE}/.." && pwd)"
elif [[ -f "${HERE}/scripts/detect-version.sh" ]]; then
  BUILDER_ROOT="$HERE"
else
  BUILDER_ROOT=""
fi

if [[ -n "$BUILDER_ROOT" && -f "${BUILDER_ROOT}/scripts/lib/native-package.sh" ]]; then
  # shellcheck disable=SC1091
  source "${BUILDER_ROOT}/scripts/lib/linux-target-detect.sh"
  # shellcheck disable=SC1091
  source "${BUILDER_ROOT}/scripts/lib/native-package.sh"
elif [[ -f "${HERE}/lib/native-package.sh" ]]; then
  # shellcheck disable=SC1091
  source "${HERE}/lib/linux-target-detect.sh"
  # shellcheck disable=SC1091
  source "${HERE}/lib/native-package.sh"
fi

APP_BIN="${GROKBOT_APP_BIN:-/usr/share/grok-bot-linux/grok-bot.bin}"
APP_BUILD_ID_FILE="${GROKBOT_APP_BUILD_ID_FILE:-/usr/share/grok-bot-linux/BUILD_ID}"
STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
STATE_DIR="${GROKBOT_STATE_DIR:-$STATE_HOME/grokbot-update-manager}"
CACHE_DIR="${GROKBOT_CACHE_DIR:-$CACHE_HOME/grokbot-update-manager}"
CONFIG_DIR="${GROKBOT_CONFIG_DIR:-$CONFIG_HOME/grokbot-update-manager}"
STATE_FILE="${STATE_DIR}/state.json"
CONFIG_FILE="${CONFIG_DIR}/config"
PACKAGES_DIR="${CACHE_DIR}/packages"
BUILD_DIR="${CACHE_DIR}/build"
LOCK_FILE="${STATE_DIR}/lock"

STATE_PY=""
if [[ -n "$BUILDER_ROOT" && -f "${BUILDER_ROOT}/scripts/lib/update_state.py" ]]; then
  STATE_PY="${BUILDER_ROOT}/scripts/lib/update_state.py"
elif [[ -f "${HERE}/lib/update_state.py" ]]; then
  STATE_PY="${HERE}/lib/update_state.py"
fi

usage() {
  cat <<'EOF'
usage: grokbot-update-manager <command>

commands:
  status [--json]     Show persisted candidate and installed state
  diagnose [--json]   Add paths, liveness, and package readiness
  check-now           Check Cursor feeds and prepare a candidate
  install-ready       Install a prepared candidate after the app exits
  rollback            Install the previous retained package
  daemon              Poll, prepare, and install in the foreground

privileged:
  install-package PATH
  install-rollback-package PATH
  install-rpm PATH
  install-rollback-rpm PATH
EOF
}

log() { printf '[grokbot-update] %s\n' "$*" >&2; }

need_python() {
  command -v python3 >/dev/null 2>&1 || {
    echo "error: python3 is required" >&2
    exit 1
  }
  [[ -n "$STATE_PY" && -f "$STATE_PY" ]] || {
    echo "error: update_state.py is missing" >&2
    exit 1
  }
}

utc_now() { date -u +%Y-%m-%dT%H:%M:%SZ; }

ensure_dirs() {
  mkdir -p "$STATE_DIR" "$CACHE_DIR" "$CONFIG_DIR" "$PACKAGES_DIR" "$BUILD_DIR"
}

load_config() {
  POLL_SECONDS="${GROKBOT_POLL_SECONDS:-21600}"
  AUTO_INSTALL="${GROKBOT_AUTO_INSTALL_ON_APP_EXIT:-true}"
  if [[ -f "$CONFIG_FILE" ]]; then
    local line key value
    while IFS= read -r line || [[ -n "$line" ]]; do
      line="${line%%#*}"
      line="${line#"${line%%[![:space:]]*}"}"
      line="${line%"${line##*[![:space:]]}"}"
      [[ -n "$line" ]] || continue
      key="${line%%=*}"
      value="${line#*=}"
      case "$key" in
        poll_seconds) POLL_SECONDS="$value" ;;
        auto_install_on_app_exit) AUTO_INSTALL="$value" ;;
      esac
    done <"$CONFIG_FILE"
  fi
  case "$AUTO_INSTALL" in
    1 | true | yes | on) AUTO_INSTALL=true ;;
    *) AUTO_INSTALL=false ;;
  esac
}

json_str() {
  python3 -c 'import json,sys; print(json.dumps(sys.argv[1] or None))' "${1-}"
}

state_dump() {
  need_python
  python3 "$STATE_PY" dump "$STATE_FILE"
}

state_merge() {
  need_python
  python3 "$STATE_PY" merge "$STATE_FILE"
}

state_get() {
  need_python
  python3 - "$STATE_FILE" "$1" <<'PY'
import json, sys
from pathlib import Path
path = Path(sys.argv[1])
key = sys.argv[2]
data = {}
if path.exists():
    data = json.loads(path.read_text(encoding="utf-8"))
value = data.get(key)
if value is None:
    raise SystemExit(0)
if isinstance(value, bool):
    print("true" if value else "false")
else:
    print(value)
PY
}

installed_version() {
  if command -v grokbot_installed_upstream_version >/dev/null 2>&1; then
    grokbot_installed_upstream_version
    return
  fi
  if command -v rpm >/dev/null 2>&1 && rpm -q grokbot-linux >/dev/null 2>&1; then
    rpm -q --qf '%{VERSION}\n' grokbot-linux
    return
  fi
  if [[ -n "$BUILDER_ROOT" && -f "${BUILDER_ROOT}/VERSION" ]]; then
    tr -d '[:space:]' <"${BUILDER_ROOT}/VERSION"
    return
  fi
  printf 'unknown\n'
}

installed_build_id() {
  if [[ -f "$APP_BUILD_ID_FILE" ]]; then
    tr -d '[:space:]' <"$APP_BUILD_ID_FILE"
    return
  fi
  if [[ -n "$BUILDER_ROOT" && -f "${BUILDER_ROOT}/BUILD_ID" ]]; then
    tr -d '[:space:]' <"${BUILDER_ROOT}/BUILD_ID"
    return
  fi
}

app_is_running() {
  local pid exe
  for pid in /proc/[0-9]*; do
    exe="$(readlink "$pid/exe" 2>/dev/null || true)"
    if [[ "$exe" == "$APP_BIN" ]]; then
      return 0
    fi
  done
  return 1
}

notify() {
  local summary="$1" body="$2"
  if ! command -v notify-send >/dev/null 2>&1; then
    log "notify-send missing; skip: ${summary}"
    return 0
  fi
  notify-send -a "Grok Bot Linux" -i grok-bot-linux \
    --hint=STRING:desktop-entry:grok-bot-linux \
    -- "$summary" "$body" || log "notify-send failed: ${summary}"
}

field() {
  printf '%s\n' "$1" | sed -n "s/^${2}=//p" | head -n1
}

refresh_installed_facts() {
  local version build
  version="$(installed_version)"
  build="$(installed_build_id || true)"
  printf '{"installed_version":%s,"installed_build_id":%s}\n' \
    "$(json_str "$version")" "$(json_str "${build:-}")" | state_merge >/dev/null
}

acquire_lock() {
  local wait_secs="${1:-0}"
  if [[ "${LOCK_HELD:-0}" == "1" ]]; then
    return 0
  fi
  ensure_dirs
  exec 9>"$LOCK_FILE"
  if [[ "$wait_secs" == "0" ]]; then
    flock -n 9 || {
      echo "error: grokbot-update-manager is already running" >&2
      exit 1
    }
  else
    flock -w "$wait_secs" 9 || {
      echo "error: grokbot-update-manager is already running" >&2
      exit 1
    }
  fi
  LOCK_HELD=1
}

validate_package_path() {
  grokbot_validate_native_package "$1"
}

validate_rpm_path() {
  validate_package_path "$1"
}

install_package_privileged() {
  grokbot_install_native_package "$1"
}

install_rpm_privileged() {
  install_package_privileged "$1"
}

run_privileged_install() {
  local subcommand="$1" package_path="$2"
  if [[ "$(id -u)" -eq 0 ]]; then
    install_package_privileged "$package_path"
    return
  fi
  if command -v pkexec >/dev/null 2>&1 && [[ -x /usr/bin/grokbot-update-manager ]]; then
    pkexec /usr/bin/grokbot-update-manager "$subcommand" "$package_path"
    return
  fi
  if [[ -x "${BUILDER_ROOT:-/}/scripts/sudo-with-alert.sh" ]]; then
    "${BUILDER_ROOT}/scripts/sudo-with-alert.sh" \
      "${BUILDER_ROOT}/scripts/install-built-package.sh" "$package_path"
    return
  fi
  echo "error: need pkexec or sudo to install ${package_path}" >&2
  exit 1
}

print_status() {
  local json="$1"
  refresh_installed_facts
  if [[ "$json" == "1" ]]; then
    state_dump
    return
  fi
  python3 - "$STATE_FILE" <<'PY'
import json, sys
from pathlib import Path
path = Path(sys.argv[1])
data = json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}
print(f"status: {data.get('status', 'idle')}")
print(f"installed: {data.get('installed_version', 'unknown')} ({data.get('installed_build_id') or 'no build id'})")
print(f"candidate: {data.get('candidate_version') or '-'} ({data.get('candidate_build_id') or '-'})")
print(f"package: {data.get('package_path') or '-'}")
print(f"rollback: {data.get('rollback_package_path') or '-'}")
print(f"last check: {data.get('last_check_at') or '-'}")
if data.get("error_message"):
    print(f"error: {data['error_message']}")
PY
}

print_diagnose() {
  local json="$1"
  refresh_installed_facts
  local running=false
  if app_is_running; then
    running=true
  fi
  if [[ "$json" == "1" ]]; then
    python3 - "$STATE_FILE" "$SELF" "${BUILDER_ROOT:-}" "$APP_BIN" "$running" "$POLL_SECONDS" "$STATE_DIR" "$CACHE_DIR" <<'PY'
import json, sys
from pathlib import Path
state_path = Path(sys.argv[1])
data = json.loads(state_path.read_text(encoding="utf-8")) if state_path.exists() else {}
data["diagnose"] = {
    "manager": sys.argv[2],
    "builder_root": sys.argv[3] or None,
    "app_bin": sys.argv[4],
    "app_running": sys.argv[5] == "true",
    "source": "feed",
    "poll_seconds": int(sys.argv[6]),
    "state_dir": sys.argv[7],
    "cache_dir": sys.argv[8],
}
json.dump(data, sys.stdout, indent=2, sort_keys=True)
sys.stdout.write("\n")
PY
    return
  fi
  print_status 0
  printf 'manager: %s\n' "$SELF"
  printf 'builder: %s\n' "${BUILDER_ROOT:-missing}"
  printf 'app bin: %s\n' "$APP_BIN"
  printf 'app running: %s\n' "$running"
  printf 'source: feed\n'
  printf 'poll seconds: %s\n' "$POLL_SECONDS"
  printf 'state dir: %s\n' "$STATE_DIR"
  printf 'cache dir: %s\n' "$CACHE_DIR"
}

prepare_candidate() {
  local version="$1" build_id="$2" deb_url="$3"
  local dest blocked_ver blocked_sha built ext format
  blocked_ver="$(state_get rollback_blocked_version || true)"
  blocked_sha="$(state_get rollback_blocked_build_id || true)"
  if [[ -n "$blocked_ver" && "$version" == "$blocked_ver" && "$build_id" == "$blocked_sha" ]]; then
    echo "error: candidate ${version} ${build_id} is blocked after rollback" >&2
    return 1
  fi
  mkdir -p "$PACKAGES_DIR" "$BUILD_DIR"

  [[ -n "$BUILDER_ROOT" ]] || {
    echo "error: update builder is missing" >&2
    return 1
  }
  printf '{"status":"building_package","error_message":null}\n' | state_merge >/dev/null
  export GROKBOT_DIST_DIR="${BUILD_DIR}/dist"
  export GROKBOT_RPMBUILD_DIR="${BUILD_DIR}/rpmbuild"
  export GROKBOT_DEBBUILD_DIR="${BUILD_DIR}/debbuild"
  export GROKBOT_PKGBUILD_DIR="${BUILD_DIR}/pkgbuild"
  mkdir -p "$GROKBOT_DIST_DIR"
  bash "${BUILDER_ROOT}/scripts/port.sh" "$version" "$build_id" "$deb_url"
  format="$(detect_package_format)"
  grokbot_native_build "$format" "$version" "$build_id"
  built="$(bash "${BUILDER_ROOT}/scripts/select-latest-package.sh" "$(grokbot_artifact_glob "$format")")"
  case "$built" in
    *.rpm) ext=rpm ;;
    *.deb) ext=deb ;;
    *.pkg.tar.zst) ext=pkg.tar.zst ;;
    *.pkg.tar.xz) ext=pkg.tar.xz ;;
    *)
      echo "error: unknown native package: ${built}" >&2
      return 1
      ;;
  esac
  dest="${PACKAGES_DIR}/grokbot-linux-${version}-${build_id:0:12}.${ext}"
  cp -a "$built" "$dest"

  validate_package_path "$dest"
  printf '{"status":"ready_to_install","candidate_version":%s,"candidate_build_id":%s,"candidate_deb_url":%s,"package_path":%s,"error_message":null}\n' \
    "$(json_str "$version")" "$(json_str "$build_id")" "$(json_str "$deb_url")" "$(json_str "$dest")" \
    | state_merge >/dev/null
}

retained_installed_package() {
  local candidate
  for candidate in \
    "${PACKAGES_DIR}/installed.rpm" \
    "${PACKAGES_DIR}/installed.deb" \
    "${PACKAGES_DIR}/installed.pkg.tar.zst" \
    "${PACKAGES_DIR}/installed.pkg.tar.xz" \
    "${PACKAGES_DIR}/installed.package"; do
    if [[ -f "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
}

retain_installed_copy() {
  local src="$1" dest kind
  kind="$(grokbot_package_kind "$src")"
  case "$kind" in
    rpm) dest="${PACKAGES_DIR}/installed.rpm" ;;
    deb) dest="${PACKAGES_DIR}/installed.deb" ;;
    pkg)
      case "$src" in
        *.pkg.tar.xz) dest="${PACKAGES_DIR}/installed.pkg.tar.xz" ;;
        *) dest="${PACKAGES_DIR}/installed.pkg.tar.zst" ;;
      esac
      ;;
    *)
      echo "error: cannot retain ${src}" >&2
      return 1
      ;;
  esac
  rm -f "${PACKAGES_DIR}/installed.rpm" \
    "${PACKAGES_DIR}/installed.deb" \
    "${PACKAGES_DIR}/installed.pkg.tar.zst" \
    "${PACKAGES_DIR}/installed.pkg.tar.xz" \
    "${PACKAGES_DIR}/installed.package"
  cp -a "$src" "$dest"
}

rollback_filename_for() {
  local src="$1" kind name version arch
  kind="$(grokbot_package_kind "$src")"
  case "$kind" in
    rpm)
      name="$(rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}.rpm' "$src" 2>/dev/null || true)"
      [[ "$name" =~ ^grokbot-linux-[0-9].*\.rpm$ ]] || name="grokbot-linux-0.0.0-0.x86_64.rpm"
      printf '%s\n' "$name"
      ;;
    deb)
      name="$(dpkg-deb -f "$src" Package)"
      version="$(dpkg-deb -f "$src" Version)"
      arch="$(dpkg-deb -f "$src" Architecture)"
      printf '%s_%s_%s.deb\n' "$name" "$version" "$arch"
      ;;
    pkg)
      name="$(grokbot_pkginfo_field "$src" pkgname)"
      version="$(grokbot_pkginfo_field "$src" pkgver)"
      arch="$(grokbot_pkginfo_field "$src" arch)"
      printf '%s-%s-%s.pkg.tar.zst\n' "$name" "$version" "$arch"
      ;;
  esac
}

privileged_subcommand_for() {
  local path="$1" op="${2:-install}"
  case "$path" in
    *.rpm)
      if [[ "$op" == "rollback" ]]; then
        printf 'install-rollback-rpm\n'
      else
        printf 'install-rpm\n'
      fi
      ;;
    *)
      if [[ "$op" == "rollback" ]]; then
        printf 'install-rollback-package\n'
      else
        printf 'install-package\n'
      fi
      ;;
  esac
}

cmd_install_ready_locked() {
  local package_path rollback_dir previous rollback_name
  package_path="$(state_get package_path || true)"
  [[ -n "$package_path" && -f "$package_path" ]] || {
    echo "error: no candidate package is ready" >&2
    printf '{"status":"failed","error_message":"no candidate package is ready"}\n' | state_merge >/dev/null
    return 1
  }
  if app_is_running; then
    printf '{"status":"waiting_for_app_exit","waiting_for_app_exit_auto_install":true,"error_message":null}\n' | state_merge >/dev/null
    notify "Grok Bot update ready" "Quit Grok Bot (File → Quit or Ctrl+Q) to install the update."
    log "waiting for Grok Bot to exit"
    return 0
  fi
  rollback_dir="${PACKAGES_DIR}/rollback"
  mkdir -p "$rollback_dir"
  previous="$(retained_installed_package || true)"
  if [[ -n "$previous" && -f "$previous" ]]; then
    rollback_name="$(rollback_filename_for "$previous")"
    cp -a "$previous" "${rollback_dir}/${rollback_name}"
    printf '{"rollback_package_path":%s}\n' "$(json_str "${rollback_dir}/${rollback_name}")" | state_merge >/dev/null
  fi
  printf '{"status":"installing","waiting_for_app_exit_auto_install":false,"error_message":null}\n' | state_merge >/dev/null
  if ! run_privileged_install "$(privileged_subcommand_for "$package_path")" "$package_path"; then
    printf '{"status":"failed","error_message":"package install failed"}\n' | state_merge >/dev/null
    notify "Grok Bot update failed" "The package manager could not install the update."
    return 1
  fi
  retain_installed_copy "$package_path"
  refresh_installed_facts
  printf '{"status":"installed","waiting_for_app_exit_auto_install":false,"error_message":null,"candidate_version":null,"candidate_build_id":null}\n' | state_merge >/dev/null
  notify "Grok Bot updated" "The new package is installed."
  log "installed $(installed_version)"
}

cmd_check_now() {
  acquire_lock 120
  ensure_dirs
  load_config
  refresh_installed_facts

  local now version build_id deb_url is_new detect_out
  now="$(utc_now)"
  printf '{"status":"checking_upstream","last_check_at":%s,"error_message":null}\n' "$(json_str "$now")" | state_merge >/dev/null

  [[ -n "$BUILDER_ROOT" ]] || {
    printf '{"status":"failed","error_message":"update builder is missing"}\n' | state_merge >/dev/null
    echo "error: update builder is missing" >&2
    exit 1
  }

  detect_out="$(
    GROKBOT_CURRENT_VERSION="$(installed_version)" \
    GROKBOT_CURRENT_BUILD_ID="$(installed_build_id || true)" \
      bash "${BUILDER_ROOT}/scripts/detect-version.sh"
  )"
  version="$(field "$detect_out" version)"
  build_id="$(field "$detect_out" build_id)"
  deb_url="$(field "$detect_out" deb_url)"
  is_new="$(field "$detect_out" is_new)"

  printf '{"last_successful_check_at":%s}\n' "$(json_str "$(utc_now)")" | state_merge >/dev/null

  if [[ "$is_new" != "true" ]]; then
    printf '{"status":"idle","error_message":null}\n' | state_merge >/dev/null
    log "no update (feed ${version} ${build_id})"
    return 0
  fi

  printf '{"status":"update_detected","candidate_version":%s,"candidate_build_id":%s,"candidate_deb_url":%s}\n' \
    "$(json_str "$version")" "$(json_str "$build_id")" "$(json_str "$deb_url")" | state_merge >/dev/null
  notify "Grok Bot update" "Version ${version} is available. Preparing the package."
  prepare_candidate "$version" "$build_id" "$deb_url"
  if [[ "$AUTO_INSTALL" == "true" ]]; then
    cmd_install_ready_locked
  fi
}

cmd_install_ready() {
  acquire_lock 120
  ensure_dirs
  load_config
  cmd_install_ready_locked
}

cmd_rollback() {
  acquire_lock 120
  ensure_dirs
  load_config
  local rollback blocked_ver blocked_sha
  rollback="$(state_get rollback_package_path || true)"
  [[ -n "$rollback" && -f "$rollback" ]] || {
    echo "error: no rollback package is retained" >&2
    exit 1
  }
  if app_is_running; then
    echo "error: close Grok Bot before rollback" >&2
    printf '{"status":"waiting_for_app_exit","error_message":"close Grok Bot before rollback"}\n' | state_merge >/dev/null
    exit 1
  fi
  blocked_ver="$(state_get candidate_version || true)"
  blocked_sha="$(state_get candidate_build_id || true)"
  printf '{"status":"installing"}\n' | state_merge >/dev/null
  run_privileged_install "$(privileged_subcommand_for "$rollback" rollback)" "$rollback"
  printf '{"status":"idle","error_message":null,"candidate_version":null,"candidate_build_id":null,"package_path":null,"waiting_for_app_exit_auto_install":false,"rollback_blocked_version":%s,"rollback_blocked_build_id":%s}\n' \
    "$(json_str "$blocked_ver")" "$(json_str "$blocked_sha")" | state_merge >/dev/null
  refresh_installed_facts
  notify "Grok Bot rolled back" "The previous package is installed."
}

cmd_daemon() {
  acquire_lock 0
  ensure_dirs
  load_config
  trap 'exit 0' TERM INT
  log "daemon start (poll ${POLL_SECONDS}s, source feed)"
  while true; do
    cmd_check_now || log "check failed; will retry"
    while [[ "$(state_get status || true)" == "waiting_for_app_exit" ]]; do
      if ! app_is_running; then
        cmd_install_ready_locked || true
        break
      fi
      sleep 15
    done
    sleep "$POLL_SECONDS"
  done
}

main() {
  local json=0 cmd="${1:-}"
  shift || true
  if [[ "${1:-}" == "--json" ]]; then
    json=1
    shift || true
  fi
  case "$cmd" in
    -h | --help | help)
      usage
      ;;
    "")
      usage >&2
      exit 2
      ;;
    status)
      ensure_dirs
      load_config
      need_python
      python3 "$STATE_PY" init "$STATE_FILE" >/dev/null
      print_status "$json"
      ;;
    diagnose)
      ensure_dirs
      load_config
      need_python
      python3 "$STATE_PY" init "$STATE_FILE" >/dev/null
      print_diagnose "$json"
      ;;
    check-now) cmd_check_now ;;
    install-ready) cmd_install_ready ;;
    rollback) cmd_rollback ;;
    daemon) cmd_daemon ;;
    install-rpm | install-package)
      [[ "$(id -u)" -eq 0 ]] || {
        echo "error: ${cmd} must run as root" >&2
        exit 1
      }
      install_package_privileged "${1:?usage: ${cmd} PATH}"
      ;;
    install-rollback-rpm | install-rollback-package)
      [[ "$(id -u)" -eq 0 ]] || {
        echo "error: ${cmd} must run as root" >&2
        exit 1
      }
      install_package_privileged "${1:?usage: ${cmd} PATH}"
      ;;
    *)
      echo "error: unknown command ${cmd}" >&2
      usage >&2
      exit 2
      ;;
  esac
}

main "$@"
