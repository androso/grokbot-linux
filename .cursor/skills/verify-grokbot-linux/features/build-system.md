# Build System

Generate native Linux packages (RPM, DEB, Arch) from Cursor's upstream Grok Bot releases. Supports building from live feeds or pinned versions, and provides Makefile convenience targets.

## Sub-features

- Auto-detect host package format (RPM/DEB/Arch)
- Download and extract upstream linux-x64 .deb
- Slim package (remove unused locales, keep required binaries)
- Install custom launcher wrapper with optimized flags
- Create desktop entry and icon
- Build native format (rpmbuild, dpkg-deb, or pacman pkg)
- Install locally with version preservation (reinstall support)
- Bootstrap full toolchain on fresh system

## How to get to it (user POV)

From a fresh clone of grokbot-linux:

```bash
# First-time setup: install build tools + build + install
make bootstrap-native

# Rebuild and reinstall (tools already present)
make install-native

# Update from Cursor feeds
make update-native

# Build specific formats
make rpm    # Fedora/RHEL
make deb    # Debian/Ubuntu
make pkg    # Arch/Manjaro
```

Individual build steps:

```bash
# Download and slim the .deb, create tarball
bash scripts/port.sh

# Build RPM from tarball
bash scripts/rpm.sh

# Install the built package
make install
```

## Driving it with shell commands

### Build System Validation (without actual builds)

Full builds are slow (download + repackage). For testing logic, validate scripts without executing:

```bash
# Syntax check all build scripts
bash -n scripts/port.sh
bash -n scripts/rpm.sh
bash -n scripts/deb.sh
bash -n scripts/pkg.sh
bash -n scripts/install-deps.sh

# Verify Makefile targets exist
make help | grep -q "bootstrap-native"
make help | grep -q "install-native"
make help | grep -q "update-native"
```

### Package Format Detection

```bash
# Source the detection library
source scripts/lib/linux-target-detect.sh

# Detect host format
FORMAT=$(detect_package_format)
echo "Host package format: $FORMAT"

# Expected values: rpm, deb, or pacman
case "$FORMAT" in
  rpm|deb|pacman) echo "✓ Valid format" ;;
  *) echo "✗ Unexpected format: $FORMAT" ;;
esac
```

### Port Script (download + slim + tarball)

**WARNING:** Downloads 110+ MB. Only run for integration testing.

```bash
# Port requires version and build ID
# Either auto-detect from live feed:
bash scripts/port.sh

# Or provide explicit version:
VERSION="0.24.0"
BUILD_ID="302d75da596fc8d11ee0446a19b31c33c6676c2c"
bash scripts/port.sh "$VERSION" "$BUILD_ID"

# Output is tarball at:
# dist/Grok_Bot_${VERSION}_linux_x64.tar.gz

# Verify tarball structure
tar -tzf dist/Grok_Bot_*_linux_x64.tar.gz | head -20
# Should contain:
# - grok-bot-linux (wrapper script)
# - grok-bot.bin (actual binary)
# - sand (symlink)
# - *.desktop files
# - resources/, locales/, etc.
```

### Native Package Build (from tarball)

```bash
# After port.sh creates tarball:

# Build for host's native format
make package

# Or explicitly:
make rpm   # Creates dist/grokbot-linux-*.rpm
make deb   # Creates dist/grokbot-linux_*.deb
make pkg   # Creates dist/grokbot-linux-*.pkg.tar.zst

# Verify package was created
ls -lh dist/grokbot-linux*
```

### Package Content Validation

```bash
# RPM
rpm -qpl dist/grokbot-linux-*.rpm | head -20

# DEB
dpkg-deb -c dist/grokbot-linux_*.deb | head -20

# Arch
tar -tzf dist/grokbot-linux-*.pkg.tar.zst | head -20

# All should contain:
# /usr/share/grok-bot-linux/grok-bot-linux
# /usr/share/grok-bot-linux/grok-bot.bin
# /usr/bin/grok-bot-linux (wrapper)
# /usr/share/applications/grok-bot-linux.desktop
# /usr/bin/grokbot-update-manager
```

### Launcher Wrapper Validation

```bash
# The wrapper should set specific Electron flags
grep -q -- "--no-sandbox" scripts/launcher.sh
grep -q -- "--renderer-process-limit=3" scripts/launcher.sh
grep -q -- "--js-flags=" scripts/launcher.sh

# Verify it renames the binary
# (upstream "grok-bot" or "sand" becomes "grok-bot.bin")
# (wrapper installs as "grok-bot-linux")
```

### Test Suite

```bash
# Comprehensive build system tests (no downloads)
bash tests/test-update-manager.sh
bash tests/test-detect-version.sh

# These validate:
# - Package format detection
# - Metadata parsing
# - Install script logic (without root)
# - State management
```

## Evidence to Capture

1. **Syntax validation** - all build scripts parse correctly
2. **Format detection** - host's native package format identified
3. **Test suite output** - comprehensive validation
4. **Makefile help** - available targets listed
5. **Package metadata** (if built) - contents listing

Save as:
```bash
ARTIFACTS_DIR="/opt/cursor/artifacts/grokbot-verify-${VERIFICATION_RUN_ID}"

# Format detection
source scripts/lib/linux-target-detect.sh
detect_package_format > "${ARTIFACTS_DIR}/detected-format.txt"

# Makefile help
make help > "${ARTIFACTS_DIR}/makefile-help.txt"

# Test results
bash tests/test-update-manager.sh 2>&1 | tee "${ARTIFACTS_DIR}/build-system-tests.txt"
```

## Gotchas

1. **Large download:** Port script downloads 110+ MB .deb. Avoid running in tests unless necessary.

2. **Build tools required:** Each package format needs specific tools:
   - RPM: `rpmbuild`, `rpm`, `desktop-file-validate`
   - DEB: `dpkg-deb` (or `ar` + `tar`)
   - Arch: custom build (no `makepkg` dependency, ships pre-built)

3. **Chrome sandbox setuid:** The `chrome-sandbox` binary must be setuid root (4755). Package install scripts handle this:
   ```bash
   chmod 4755 /usr/share/grok-bot-linux/chrome-sandbox
   ```

4. **No single-process mode:** The launcher wrapper does NOT pass `--single-process` because that breaks Computer view. Three renderer processes are allowed (`--renderer-process-limit=3`).

5. **Electron 42 crashpad:** The `chrome_crashpad_handler` binary must be present even with crash reporting disabled, or Electron FATALs during startup. The wrapper flags prevent the handler from staying resident.

6. **Locale slimming:** Only `en-US.pak` (or `en-GB.pak` fallback) is kept from the locales directory. Other languages are removed to save space.

7. **Reinstall same version:** The install logic supports reinstalling the same NEVRA/version. This is important for testing local rebuilds:
   ```bash
   dnf reinstall grokbot-linux  # RPM
   apt install --reinstall grokbot-linux  # DEB
   pacman -U grokbot-linux-*.pkg.tar.zst  # Arch
   ```

8. **Binary rename:** Upstream ships `sand` or `grok-bot` binary. The port script renames to `grok-bot.bin` and installs the wrapper as `grok-bot-linux`.

9. **Desktop entry aliases:** Two desktop files ship:
   - `grok-bot-linux.desktop` (visible in menus)
   - `sand.desktop` (hidden, for Electron's fallback lookup)

10. **Update manager inclusion:** By default, packages include the update manager and systemd service. To build without updater:
    ```bash
    PACKAGE_WITH_UPDATER=0 make package
    ```

11. **Version file precedence:** During build, `VERSION` and `BUILD_ID` files in repo root determine metadata. After package install, these live in `/usr/share/grok-bot-linux/`.

12. **Dist directory override:** Set `GROKBOT_DIST_DIR` to change where packages are built:
    ```bash
    GROKBOT_DIST_DIR=/tmp/my-build make rpm
    ```

13. **Atomic/ostree incompatibility:** Silverblue, Kinoite, Bazzite, etc. cannot install RPM/DEB packages in the base system. Users must build inside toolbox/distrobox. This is documented in README but not enforced by scripts.

14. **Architecture:** Only `x86_64`/`amd64` is supported. ARM64 would require a different upstream .deb URL (currently downloads.cursor.com doesn't serve arm64 Grok Bot for Linux).
