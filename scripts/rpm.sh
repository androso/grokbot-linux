#!/usr/bin/env bash
# Build an RPM of the low-RAM Grok Bot tarball into dist/.
set -euo pipefail
unset CDPATH

REPO_ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
# shellcheck disable=SC1091
source "${REPO_ROOT}/scripts/lib/package-common.sh"

package_need rpmbuild
package_need tar
package_resolve_version "$@"
package_ensure_tarball

TOPDIR="${GROKBOT_RPMBUILD_DIR:-${REPO_ROOT}/.rpmbuild}"
rm -rf "$TOPDIR"
mkdir -p "${TOPDIR}"/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS}

package_prepare_sources_dir "${TOPDIR}/SOURCES"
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
