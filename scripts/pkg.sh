#!/usr/bin/env bash
# Build an Arch pacman package of the low-RAM Grok Bot tarball into dist/.
set -euo pipefail
unset CDPATH

REPO_ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
# shellcheck disable=SC1091
source "${REPO_ROOT}/scripts/lib/package-common.sh"

package_need tar
package_need makepkg
package_resolve_version "$@"
package_ensure_tarball

if [[ "$(id -u)" -eq 0 ]]; then
  echo "error: makepkg refuses to run as root" >&2
  exit 1
fi

PKGDIR="${GROKBOT_PKGBUILD_DIR:-${REPO_ROOT}/.pkgbuild}"
rm -rf "$PKGDIR"
mkdir -p "$PKGDIR"

package_prepare_sources_dir "$PKGDIR"

if [[ "$PACKAGE_WITH_UPDATER" == "1" ]]; then
  sed \
    -e "s/@VER@/${VER}/g" \
    -e "s/@RELEASE@/${PACKAGE_RELEASE}/g" \
    -e "s/@PACKAGE_WITH_UPDATER@/${PACKAGE_WITH_UPDATER}/g" \
    -e "s/@UPDATER_DEPENDS@/curl python dpkg fakeroot polkit desktop-file-utils xz tar/" \
    "${REPO_ROOT}/packaging/PKGBUILD.in" >"${PKGDIR}/PKGBUILD"
else
  sed \
    -e "s/@VER@/${VER}/g" \
    -e "s/@RELEASE@/${PACKAGE_RELEASE}/g" \
    -e "s/@PACKAGE_WITH_UPDATER@/${PACKAGE_WITH_UPDATER}/g" \
    -e "/@UPDATER_DEPENDS@/d" \
    "${REPO_ROOT}/packaging/PKGBUILD.in" >"${PKGDIR}/PKGBUILD"
fi

echo "makepkg grokbot-linux ${VER} from ${TARBALL}" >&2
(
  cd "$PKGDIR"
  makepkg -f --nodeps >&2
)

mkdir -p "$DIST_DIR"
shopt -s nullglob
found=0
for pkg in "${PKGDIR}"/grokbot-linux-*.pkg.tar.*; do
  [[ -f "$pkg" ]] || continue
  dest="${DIST_DIR}/$(basename "$pkg")"
  cp -a "$pkg" "$dest"
  printf '%s\n' "$dest"
  found=1
done
if [[ "$found" -eq 0 ]]; then
  echo "error: makepkg produced no package under ${PKGDIR}" >&2
  exit 1
fi
