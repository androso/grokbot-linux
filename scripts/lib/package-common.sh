#!/usr/bin/env bash
# Shared helpers for rpm.sh, deb.sh, and pkg.sh.
# Caller must set REPO_ROOT. This file does not use set -e so it can be sourced.

PACKAGE_NAME="${PACKAGE_NAME:-grokbot-linux}"
PACKAGE_RELEASE="${PACKAGE_RELEASE:-3}"
PACKAGE_WITH_UPDATER="${PACKAGE_WITH_UPDATER:-1}"
DIST_DIR="${GROKBOT_DIST_DIR:-${REPO_ROOT}/dist}"

package_field() {
  printf '%s\n' "$1" | sed -n "s/^${2}=//p" | head -n1
}

package_read_pin() {
  local path="$1" fallback="$2" value
  if [[ ! -f "$path" ]]; then
    printf '%s\n' "$fallback"
    return
  fi
  value="$(tr -d '[:space:]' <"$path")"
  printf '%s\n' "${value:-$fallback}"
}

package_need() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "error: missing required command: $1" >&2
    exit 1
  }
}

package_resolve_version() {
  if [[ "$#" -eq 0 ]]; then
    VER="$(package_read_pin "${REPO_ROOT}/VERSION" "")"
    BUILD_ID="$(package_read_pin "${REPO_ROOT}/BUILD_ID" "")"
    if [[ -z "$VER" || -z "$BUILD_ID" ]]; then
      local detect_out
      detect_out="$(bash "${REPO_ROOT}/scripts/detect-version.sh")"
      VER="$(package_field "$detect_out" version)"
      BUILD_ID="$(package_field "$detect_out" build_id)"
    fi
  elif [[ "$#" -eq 2 ]]; then
    VER="$1"
    BUILD_ID="$2"
  else
    echo "usage: $0 [<x.y.z> <build_id>]" >&2
    exit 2
  fi
}

package_ensure_tarball() {
  TARBALL="${DIST_DIR}/Grok_Bot_${VER}_linux_x64.tar.gz"
  if [[ ! -f "$TARBALL" ]]; then
    echo "tarball missing; running port.sh ${VER} ${BUILD_ID}" >&2
    bash "${REPO_ROOT}/scripts/port.sh" "$VER" "$BUILD_ID"
  fi
  if [[ ! -f "$TARBALL" ]]; then
    echo "error: tarball missing: ${TARBALL}" >&2
    exit 1
  fi
}

package_copy_update_builder() {
  local dest="$1"
  mkdir -p "${dest}/scripts/lib" "${dest}/packaging"
  printf '%s\n' "$VER" >"${dest}/VERSION"
  printf '%s\n' "$BUILD_ID" >"${dest}/BUILD_ID"
  cp "${REPO_ROOT}/scripts/detect-version.sh" \
    "${REPO_ROOT}/scripts/port.sh" \
    "${REPO_ROOT}/scripts/rpm.sh" \
    "${REPO_ROOT}/scripts/deb.sh" \
    "${REPO_ROOT}/scripts/pkg.sh" \
    "${REPO_ROOT}/scripts/launcher.sh" \
    "${REPO_ROOT}/scripts/update-manager.sh" \
    "${REPO_ROOT}/scripts/install-deps.sh" \
    "${REPO_ROOT}/scripts/install-built-package.sh" \
    "${REPO_ROOT}/scripts/select-latest-package.sh" \
    "${REPO_ROOT}/scripts/sudo-with-alert.sh" \
    "${dest}/scripts/"
  cp "${REPO_ROOT}/scripts/lib/"*.py "${REPO_ROOT}/scripts/lib/"*.sh "${dest}/scripts/lib/"
  cp "${REPO_ROOT}/packaging/grokbot-linux.spec" \
    "${REPO_ROOT}/packaging/grokbot-update-manager.service" \
    "${REPO_ROOT}/packaging/grokbot-update-manager-user-service.sh" \
    "${REPO_ROOT}/packaging/org.grokbot.linux.update.policy" \
    "${REPO_ROOT}/packaging/grok-bot.desktop" \
    "${REPO_ROOT}/packaging/sand.desktop" \
    "${REPO_ROOT}/packaging/PKGBUILD.in" \
    "${REPO_ROOT}/packaging/PAYLOAD_LICENSE" \
    "${dest}/packaging/"
}

package_make_update_builder_tar() {
  local dest_tar="$1"
  local staging
  staging="$(mktemp -d "${TMPDIR:-/tmp}/grokbot-builder.XXXXXX")"
  package_copy_update_builder "${staging}/update-builder"
  tar -C "$staging" -czf "$dest_tar" update-builder
  rm -rf "$staging"
}

package_prepare_sources_dir() {
  local dest="$1"
  mkdir -p "$dest"
  cp "$TARBALL" "$dest/"
  cp "${REPO_ROOT}/scripts/launcher.sh" "$dest/launcher.sh"
  cp "${REPO_ROOT}/scripts/update-manager.sh" "$dest/update-manager.sh"
  cp "${REPO_ROOT}/packaging/grokbot-update-manager.service" "$dest/"
  cp "${REPO_ROOT}/packaging/grokbot-update-manager-user-service.sh" "$dest/"
  cp "${REPO_ROOT}/packaging/org.grokbot.linux.update.policy" "$dest/"
  cp "${REPO_ROOT}/packaging/grok-bot.desktop" "$dest/"
  cp "${REPO_ROOT}/packaging/sand.desktop" "$dest/"
  cp "${REPO_ROOT}/packaging/PAYLOAD_LICENSE" "$dest/"
  cp "${REPO_ROOT}/scripts/lib/stage-package-tree.sh" "$dest/stage-package-tree.sh"
  printf '%s\n' "$VER" >"${dest}/VERSION"
  printf '%s\n' "$BUILD_ID" >"${dest}/BUILD_ID"
  package_make_update_builder_tar "${dest}/update-builder.tar.gz"
}
