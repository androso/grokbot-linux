#!/usr/bin/env bash
# Build a Fedora RPM of the low-RAM Grok Bot tarball into dist/.
set -euo pipefail
unset CDPATH

REPO_ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"

need() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "error: missing required command: $1" >&2
    exit 1
  }
}

need rpmbuild
need tar

PACKAGE_WITH_UPDATER="${PACKAGE_WITH_UPDATER:-1}"
DIST_DIR="${GROKBOT_DIST_DIR:-${REPO_ROOT}/dist}"

field() {
  printf '%s\n' "$1" | sed -n "s/^${2}=//p" | head -n1
}

read_pin() {
  local path="$1" fallback="$2" value
  if [[ ! -f "$path" ]]; then
    printf '%s\n' "$fallback"
    return
  fi
  value="$(tr -d '[:space:]' <"$path")"
  printf '%s\n' "${value:-$fallback}"
}

if [[ "$#" -eq 0 ]]; then
  VER="$(read_pin "${REPO_ROOT}/VERSION" "")"
  BUILD_ID="$(read_pin "${REPO_ROOT}/BUILD_ID" "")"
  if [[ -z "$VER" || -z "$BUILD_ID" ]]; then
    DETECT_OUT="$(bash "${REPO_ROOT}/scripts/detect-version.sh")"
    VER="$(field "$DETECT_OUT" version)"
    BUILD_ID="$(field "$DETECT_OUT" build_id)"
  fi
elif [[ "$#" -eq 2 ]]; then
  VER="$1"
  BUILD_ID="$2"
else
  echo "usage: $0 [<x.y.z> <build_id>]" >&2
  exit 2
fi

TARBALL="${DIST_DIR}/Grok_Bot_${VER}_linux_x64.tar.gz"
if [[ ! -f "$TARBALL" ]]; then
  echo "tarball missing; running port.sh ${VER} ${BUILD_ID}" >&2
  bash "${REPO_ROOT}/scripts/port.sh" "$VER" "$BUILD_ID"
fi
if [[ ! -f "$TARBALL" ]]; then
  echo "error: tarball missing: ${TARBALL}" >&2
  exit 1
fi

TOPDIR="${GROKBOT_RPMBUILD_DIR:-${REPO_ROOT}/.rpmbuild}"
rm -rf "$TOPDIR"
mkdir -p "${TOPDIR}"/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS}

cp "$TARBALL" "${TOPDIR}/SOURCES/"
cp "${REPO_ROOT}/scripts/launcher.sh" "${TOPDIR}/SOURCES/launcher.sh"
cp "${REPO_ROOT}/scripts/update-manager.sh" "${TOPDIR}/SOURCES/update-manager.sh"
cp "${REPO_ROOT}/packaging/grokbot-update-manager.service" "${TOPDIR}/SOURCES/"
cp "${REPO_ROOT}/packaging/grokbot-update-manager-user-service.sh" "${TOPDIR}/SOURCES/"
cp "${REPO_ROOT}/packaging/org.grokbot.linux.update.policy" "${TOPDIR}/SOURCES/"
printf '%s\n' "$VER" >"${TOPDIR}/SOURCES/VERSION"
printf '%s\n' "$BUILD_ID" >"${TOPDIR}/SOURCES/BUILD_ID"

BUILDER_STAGING="${TOPDIR}/SOURCES/update-builder"
mkdir -p "${BUILDER_STAGING}/scripts/lib" "${BUILDER_STAGING}/packaging"
cp "${TOPDIR}/SOURCES/VERSION" "${TOPDIR}/SOURCES/BUILD_ID" "${BUILDER_STAGING}/"
cp "${REPO_ROOT}/scripts/detect-version.sh" \
  "${REPO_ROOT}/scripts/port.sh" \
  "${REPO_ROOT}/scripts/rpm.sh" \
  "${REPO_ROOT}/scripts/launcher.sh" \
  "${REPO_ROOT}/scripts/update-manager.sh" \
  "${REPO_ROOT}/scripts/install-deps.sh" \
  "${REPO_ROOT}/scripts/select-latest-package.sh" \
  "${REPO_ROOT}/scripts/sudo-with-alert.sh" \
  "${BUILDER_STAGING}/scripts/"
cp "${REPO_ROOT}/scripts/lib/"*.py "${REPO_ROOT}/scripts/lib/"*.sh "${BUILDER_STAGING}/scripts/lib/"
cp "${REPO_ROOT}/packaging/grokbot-linux.spec" \
  "${REPO_ROOT}/packaging/grokbot-update-manager.service" \
  "${REPO_ROOT}/packaging/grokbot-update-manager-user-service.sh" \
  "${REPO_ROOT}/packaging/org.grokbot.linux.update.policy" \
  "${BUILDER_STAGING}/packaging/"
tar -C "${TOPDIR}/SOURCES" -czf "${TOPDIR}/SOURCES/update-builder.tar.gz" update-builder
rm -rf "$BUILDER_STAGING"

cp "${REPO_ROOT}/packaging/grokbot-linux.spec" "${TOPDIR}/SPECS/grokbot-linux.spec"

echo "rpmbuild grokbot-linux ${VER} from ${TARBALL}" >&2
rpmbuild -bb \
  --define "_topdir ${TOPDIR}" \
  --define "grok_ver ${VER}" \
  --define "package_with_updater ${PACKAGE_WITH_UPDATER}" \
  "${TOPDIR}/SPECS/grokbot-linux.spec"

mkdir -p "$DIST_DIR"
shopt -s nullglob
found=0
for rpm in "${TOPDIR}/RPMS"/*/*.rpm; do
  dest="${DIST_DIR}/$(basename "$rpm")"
  cp -a "$rpm" "$dest"
  if ! rpm -qp "$dest" >/dev/null; then
    echo "error: rpmbuild wrote an unreadable package: ${dest}" >&2
    exit 1
  fi
  printf '%s\n' "$dest"
  found=1
done
if [[ "$found" -eq 0 ]]; then
  echo "error: rpmbuild produced no RPM under ${TOPDIR}/RPMS" >&2
  exit 1
fi
