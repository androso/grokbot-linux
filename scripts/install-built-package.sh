#!/usr/bin/env bash
# Install a built grokbot-linux rpm, deb, or pacman package. Must run as root.
set -euo pipefail
unset CDPATH

SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/lib/native-package.sh"

if [[ "$(id -u)" -ne 0 ]]; then
  echo "error: install-built-package.sh must run as root" >&2
  exit 1
fi

path="${1:?usage: install-built-package.sh /absolute/path/to/package}"
if [[ "$path" != /* ]]; then
  path="$(readlink -f "$path")"
fi
grokbot_install_native_package "$path"
