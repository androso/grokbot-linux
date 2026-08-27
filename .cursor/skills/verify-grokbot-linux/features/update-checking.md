# Update Checking

Check Cursor's update feeds for new versions, prepare candidate packages, and optionally auto-install when the app exits.

## Sub-features

- Query Cursor update feeds for latest version
- Compare against installed version
- Download upstream .deb (110+ MB)
- Repackage for native format (RPM/DEB/Arch)
- Validate prepared package
- Update state.json with candidate info
- Send desktop notifications (if available)
- Auto-install logic (configurable)
- Rollback blocking (prevent reinstalling rolled-back version)

## How to get to it (user POV)

After installing grokbot-linux:

```bash
# Manual check (one-time)
grokbot-update-manager check-now

# Enable automatic checks (daemon)
systemctl --user enable --now grokbot-update-manager.service

# Check daemon status
systemctl --user status grokbot-update-manager.service
```

From the repository:

```bash
bash scripts/update-manager.sh check-now
```

The daemon runs `check-now` on a configurable interval (default 6 hours), then auto-installs if configured.

## Driving it with shell commands

### Simulated Update Check (without real download)

**WARNING:** Full `check-now` downloads 110+ MB .deb and rebuilds packages. For testing logic only, use the test suite.

```bash
# The existing test suite validates check logic without downloading
bash tests/test-update-manager.sh

# This includes testing:
# - Version comparison logic
# - State transitions
# - Rollback blocking
# - Package validation
```

### Check-Now State Progression

When `check-now` runs, state progresses through:

1. `"status": "checking_upstream"` - querying feed
2. `"status": "update_detected"` (if new version found) - candidate identified
3. `"status": "building_package"` - downloading and repackaging
4. `"status": "ready_to_install"` - package ready, waiting for install
5. `"status": "waiting_for_app_exit"` (if auto-install enabled and app running) - waiting for user to close app
6. `"status": "installing"` - running privileged install
7. `"status": "installed"` - success, or `"status": "failed"` with error_message

You can simulate and observe these states:

```bash
export GROKBOT_STATE_DIR="/tmp/grokbot-verify-$$/state"
mkdir -p "$GROKBOT_STATE_DIR"

# Initialize state
python3 scripts/lib/update_state.py init "${GROKBOT_STATE_DIR}/state.json" >/dev/null

# Simulate state transitions
echo '{"status":"checking_upstream","last_check_at":"2026-08-27T00:00:00Z"}' | \
  python3 scripts/lib/update_state.py merge "${GROKBOT_STATE_DIR}/state.json" >/dev/null

bash scripts/update-manager.sh status
# Output: status: checking_upstream

echo '{"status":"ready_to_install","candidate_version":"0.99.0"}' | \
  python3 scripts/lib/update_state.py merge "${GROKBOT_STATE_DIR}/state.json" >/dev/null

bash scripts/update-manager.sh status | grep "candidate: 0.99.0"
```

### Version Comparison Logic

```bash
# Set current version to trigger "new" detection
export GROKBOT_CURRENT_VERSION="0.20.0"
export GROKBOT_CURRENT_BUILD_ID="aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"

# Detect latest (uses live feed or mocked data)
DETECT_OUT=$(bash scripts/detect-version.sh)

echo "$DETECT_OUT"
# Should include: is_new=true (if feed has newer version)
```

### Rollback Blocking

After a rollback, the update manager blocks reinstalling the rolled-back version:

```bash
export GROKBOT_STATE_DIR="/tmp/grokbot-verify-$$/state"
mkdir -p "$GROKBOT_STATE_DIR"

# Simulate a rollback that blocked version 0.25.0
echo '{"rollback_blocked_version":"0.25.0","rollback_blocked_build_id":"abc123..."}' | \
  python3 scripts/lib/update_state.py merge "${GROKBOT_STATE_DIR}/state.json" >/dev/null

# Now if check-now detects 0.25.0 again, prepare_candidate() should refuse it
# This is tested in test-update-manager.sh
```

### Configuration Impact

```bash
export GROKBOT_CONFIG_DIR="/tmp/grokbot-verify-$$/config"
mkdir -p "$GROKBOT_CONFIG_DIR"

# Disable auto-install
cat > "${GROKBOT_CONFIG_DIR}/config" <<EOF
auto_install_on_app_exit=false
EOF

# After check-now with this config:
# - State goes to "ready_to_install" (not "waiting_for_app_exit")
# - User must manually run "grokbot-update-manager install-ready"
```

## Evidence to Capture

1. **Test suite output** - comprehensive validation without downloads
2. **State transitions** - state.json snapshots at each stage
3. **Version detection** - detect-version.sh output showing is_new logic
4. **Config impact** - behavior with/without auto_install enabled

Save as:
```bash
ARTIFACTS_DIR="/opt/cursor/artifacts/grokbot-verify-${VERIFICATION_RUN_ID}"

# Test suite (covers most check-now logic)
bash tests/test-update-manager.sh 2>&1 | tee "${ARTIFACTS_DIR}/update-check-tests.txt"

# State file snapshots
cp "${GROKBOT_STATE_DIR}/state.json" "${ARTIFACTS_DIR}/state-after-check.json" || true
```

## Gotchas

1. **Large download:** Full check-now downloads 110+ MB .deb from downloads.cursor.com. Only run this when necessary for integration testing, not for unit/logic tests.

2. **Build requirements:** Repackaging requires:
   - For RPM: `rpmbuild`, `rpm`, `desktop-file-validate`
   - For DEB: `dpkg-deb` (or `ar` + `tar`)
   - For Arch: `makepkg` environment or manual pacman pkg creation
   - All formats: `tar`, `gzip`, `curl`

3. **Network dependency:** Requires HTTPS access to downloads.cursor.com. Feed check queries darwin/win32 endpoints (linux feed is not populated).

4. **No parallel checks:** The update manager uses flock on `$STATE_DIR/lock` to prevent concurrent check-now runs.

5. **Rollback blocking persists:** Once a version is blocked (after rollback), it stays blocked in state.json until manually cleared. This prevents update loops.

6. **Package validation:** After building, `grokbot_validate_native_package()` checks:
   - File exists and is readable
   - Correct format (RPM/DEB/PKG)
   - Package metadata is parseable
   - Incorrect packages are rejected before setting "ready_to_install"

7. **Notifications:** Uses `notify-send` if available. If not installed, logs the notification text but doesn't fail. The hints include `desktop-entry:grok-bot-linux` for proper icon/grouping.

8. **Daemon mode:** The `daemon` command runs check-now in a loop with configured poll interval. It also watches for "waiting_for_app_exit" state and triggers install when app closes.

9. **Install requires privilege:** Even if check-now prepares a package, the actual install step requires root/pkexec. The update manager escalates at install time, not during check/build.

10. **Build artifacts:** The build process creates temporary directories:
    - `$GROKBOT_DIST_DIR/dist` (tarballs)
    - `$GROKBOT_RPMBUILD_DIR` (RPM buildroot)
    - `$GROKBOT_DEBBUILD_DIR` (DEB buildroot)
    - `$GROKBOT_PKGBUILD_DIR` (Arch buildroot)
    
    These default to `$CACHE_DIR/build/*` and are reused across builds.

11. **Success doesn't mean installed:** "ready_to_install" status means the package is built and validated, but NOT installed. User must run `install-ready` or wait for daemon to trigger it.
