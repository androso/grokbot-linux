#!/usr/bin/env bash
# Local Grok Bot update manager. Mirrors the Codex native-update command set.
set -euo pipefail
unset CDPATH

SELF="$(readlink -f "$0")"
HERE="$(cd "$(dirname "$SELF")" && pwd)"

if [[ -d /usr/share/grok-bot/update-builder/scripts ]]; then
  BUILDER_ROOT="/usr/share/grok-bot/update-builder"
elif [[ -f "${HERE}/detect-version.sh" ]]; then
  BUILDER_ROOT="$(cd "${HERE}/.." && pwd)"
elif [[ -f "${HERE}/scripts/detect-version.sh" ]]; then
  BUILDER_ROOT="$HERE"
else
  BUILDER_ROOT=""
fi

APP_BIN="${GROKBOT_APP_BIN:-/usr/share/grok-bot/grok-bot.bin}"
APP_BUILD_ID_FILE="${GROKBOT_APP_BUILD_ID_FILE:-/usr/share/grok-bot/BUILD_ID}"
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
  SOURCE="${GROKBOT_UPDATE_SOURCE:-feed}"
  GITHUB_REPO="${GROKBOT_GITHUB_REPO:-}"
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
        source) SOURCE="$value" ;;
        github_repo) GITHUB_REPO="$value" ;;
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
  if rpm -q grokbot-linux >/dev/null 2>&1; then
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
  notify-send -a "Grok Bot" -i grok-bot \
    --hint=STRING:desktop-entry:grok-bot \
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

validate_rpm_path() {
  local rpm_path="$1"
  local base name arch real home_dir allowed
  [[ "$rpm_path" == /* ]] || {
    echo "error: rpm path must be absolute" >&2
    exit 1
  }
  [[ -f "$rpm_path" ]] || {
    echo "error: rpm is missing: ${rpm_path}" >&2
    exit 1
  }
  base="$(basename "$rpm_path")"
  [[ "$base" =~ ^grokbot-linux-[0-9][0-9A-Za-z._+-]*\.rpm$ ]] || {
    echo "error: refusing rpm name ${base}" >&2
    exit 1
  }
  name="$(rpm -qp --qf '%{NAME}' "$rpm_path")"
  arch="$(rpm -qp --qf '%{ARCH}' "$rpm_path")"
  [[ "$name" == "grokbot-linux" ]] || {
    echo "error: package name is ${name}, not grokbot-linux" >&2
    exit 1
  }
  [[ "$arch" == "x86_64" ]] || {
    echo "error: package arch is ${arch}, not x86_64" >&2
    exit 1
  }
  real="$(readlink -f "$rpm_path")"
  if [[ -n "${PKEXEC_UID:-}" ]]; then
    home_dir="$(getent passwd "$PKEXEC_UID" | cut -d: -f6 || true)"
    allowed="${home_dir}/.cache/grokbot-update-manager/"
    [[ -n "$home_dir" && "$real" == "$allowed"* ]] || {
      echo "error: rpm must live under ${allowed}" >&2
      exit 1
    }
  fi
}

install_rpm_privileged() {
  local rpm_path="$1" nevra
  validate_rpm_path "$rpm_path"
  if command -v dnf >/dev/null 2>&1; then
    nevra="$(rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' "$rpm_path")"
    # dnf install is a no-op when NEVRA is already installed, even if the
    # payload changed (same version/release rebuild).
    if rpm -q "$nevra" >/dev/null 2>&1; then
      dnf reinstall -y "$rpm_path"
    else
      dnf install -y "$rpm_path"
    fi
  else
    rpm -Uvh --force "$rpm_path"
  fi
}

run_privileged_install() {
  local subcommand="$1" rpm_path="$2"
  if [[ "$(id -u)" -eq 0 ]]; then
    install_rpm_privileged "$rpm_path"
    return
  fi
  if command -v pkexec >/dev/null 2>&1 && [[ -x /usr/bin/grokbot-update-manager ]]; then
    pkexec /usr/bin/grokbot-update-manager "$subcommand" "$rpm_path"
    return
  fi
  if [[ -x "${BUILDER_ROOT:-/}/scripts/sudo-with-alert.sh" ]]; then
    "${BUILDER_ROOT}/scripts/sudo-with-alert.sh" dnf install -y "$rpm_path"
    return
  fi
  echo "error: need pkexec or sudo to install ${rpm_path}" >&2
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
    python3 - "$STATE_FILE" "$SELF" "${BUILDER_ROOT:-}" "$APP_BIN" "$running" "$SOURCE" "${GITHUB_REPO:-}" "$POLL_SECONDS" "$STATE_DIR" "$CACHE_DIR" <<'PY'
import json, sys
from pathlib import Path
state_path = Path(sys.argv[1])
data = json.loads(state_path.read_text(encoding="utf-8")) if state_path.exists() else {}
data["diagnose"] = {
    "manager": sys.argv[2],
    "builder_root": sys.argv[3] or None,
    "app_bin": sys.argv[4],
    "app_running": sys.argv[5] == "true",
    "source": sys.argv[6],
    "github_repo": sys.argv[7] or None,
    "poll_seconds": int(sys.argv[8]),
    "state_dir": sys.argv[9],
    "cache_dir": sys.argv[10],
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
  printf 'source: %s\n' "$SOURCE"
  printf 'github repo: %s\n' "${GITHUB_REPO:-}"
  printf 'poll seconds: %s\n' "$POLL_SECONDS"
  printf 'state dir: %s\n' "$STATE_DIR"
  printf 'cache dir: %s\n' "$CACHE_DIR"
}

fetch_github_rpm() {
  local repo="$1" dest="$2" api asset
  [[ -n "$repo" ]] || {
    echo "error: github_repo is empty" >&2
    return 1
  }
  api="$(mktemp)"
  curl --fail --silent --show-error --location --max-time 30 \
    -o "$api" "https://api.github.com/repos/${repo}/releases/latest"
  asset="$(python3 - "$api" <<'PY'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
for asset in data.get("assets") or []:
    name = str(asset.get("name") or "")
    if name.startswith("grokbot-linux-") and name.endswith(".rpm"):
        print(asset.get("browser_download_url") or "")
        break
PY
)"
  rm -f "$api"
  [[ -n "$asset" ]] || {
    echo "error: no grokbot-linux RPM on the latest GitHub release" >&2
    return 1
  }
  curl --fail --location --retry 3 --retry-all-errors --max-time 600 \
    --output "$dest" "$asset"
}

prepare_candidate() {
  local version="$1" build_id="$2" deb_url="$3"
  local rpm_name dest blocked_ver blocked_sha built
  blocked_ver="$(state_get rollback_blocked_version || true)"
  blocked_sha="$(state_get rollback_blocked_build_id || true)"
  if [[ -n "$blocked_ver" && "$version" == "$blocked_ver" && "$build_id" == "$blocked_sha" ]]; then
    echo "error: candidate ${version} ${build_id} is blocked after rollback" >&2
    return 1
  fi
  rpm_name="grokbot-linux-${version}-${build_id:0:12}.rpm"
  dest="${PACKAGES_DIR}/${rpm_name}"
  mkdir -p "$PACKAGES_DIR" "$BUILD_DIR"

  case "$SOURCE" in
    github)
      printf '{"status":"downloading_package","error_message":null}\n' | state_merge >/dev/null
      fetch_github_rpm "$GITHUB_REPO" "$dest"
      ;;
    feed | *)
      [[ -n "$BUILDER_ROOT" ]] || {
        echo "error: update builder is missing" >&2
        return 1
      }
      printf '{"status":"building_package","error_message":null}\n' | state_merge >/dev/null
      export GROKBOT_DIST_DIR="${BUILD_DIR}/dist"
      export GROKBOT_RPMBUILD_DIR="${BUILD_DIR}/rpmbuild"
      mkdir -p "$GROKBOT_DIST_DIR"
      bash "${BUILDER_ROOT}/scripts/port.sh" "$version" "$build_id" "$deb_url"
      bash "${BUILDER_ROOT}/scripts/rpm.sh" "$version" "$build_id"
      built="$(bash "${BUILDER_ROOT}/scripts/select-latest-package.sh" "${GROKBOT_DIST_DIR}/grokbot-linux-*.rpm")"
      cp -a "$built" "$dest"
      ;;
  esac

  validate_rpm_path "$dest"
  printf '{"status":"ready_to_install","candidate_version":%s,"candidate_build_id":%s,"candidate_deb_url":%s,"package_path":%s,"error_message":null}\n' \
    "$(json_str "$version")" "$(json_str "$build_id")" "$(json_str "$deb_url")" "$(json_str "$dest")" \
    | state_merge >/dev/null
}

cmd_install_ready_locked() {
  local package_path rollback_dir
  package_path="$(state_get package_path || true)"
  [[ -n "$package_path" && -f "$package_path" ]] || {
    echo "error: no candidate package is ready" >&2
    printf '{"status":"failed","error_message":"no candidate package is ready"}\n' | state_merge >/dev/null
    return 1
  }
  if app_is_running; then
    printf '{"status":"waiting_for_app_exit","waiting_for_app_exit_auto_install":true,"error_message":null}\n' | state_merge >/dev/null
    notify "Grok Bot update ready" "Close Grok Bot to install the update."
    log "waiting for Grok Bot to exit"
    return 0
  fi
  rollback_dir="${PACKAGES_DIR}/rollback"
  mkdir -p "$rollback_dir"
  if [[ -f "${PACKAGES_DIR}/installed.rpm" ]]; then
    local rollback_name
    rollback_name="$(rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}.rpm' "${PACKAGES_DIR}/installed.rpm" 2>/dev/null || true)"
    [[ "$rollback_name" =~ ^grokbot-linux-[0-9].*\.rpm$ ]] || rollback_name="grokbot-linux-0.0.0-0.x86_64.rpm"
    cp -a "${PACKAGES_DIR}/installed.rpm" "${rollback_dir}/${rollback_name}"
    printf '{"rollback_package_path":%s}\n' "$(json_str "${rollback_dir}/${rollback_name}")" | state_merge >/dev/null
  fi
  printf '{"status":"installing","waiting_for_app_exit_auto_install":false,"error_message":null}\n' | state_merge >/dev/null
  if ! run_privileged_install install-rpm "$package_path"; then
    printf '{"status":"failed","error_message":"package install failed"}\n' | state_merge >/dev/null
    notify "Grok Bot update failed" "The package manager could not install the update."
    return 1
  fi
  cp -a "$package_path" "${PACKAGES_DIR}/installed.rpm"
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
  run_privileged_install install-rollback-rpm "$rollback"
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
  log "daemon start (poll ${POLL_SECONDS}s, source ${SOURCE})"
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
    install-rpm)
      [[ "$(id -u)" -eq 0 ]] || {
        echo "error: install-rpm must run as root" >&2
        exit 1
      }
      install_rpm_privileged "${1:?usage: install-rpm PATH}"
      ;;
    install-rollback-rpm)
      [[ "$(id -u)" -eq 0 ]] || {
        echo "error: install-rollback-rpm must run as root" >&2
        exit 1
      }
      install_rpm_privileged "${1:?usage: install-rollback-rpm PATH}"
      ;;
    *)
      echo "error: unknown command ${cmd}" >&2
      usage >&2
      exit 2
      ;;
  esac
}

main "$@"
