---
name: verify-grokbot-linux
description: Launch and verify the grokbot-linux update manager CLI. Tests package building, version detection, and update management commands without requiring root privileges or downloading large .deb files. Use when validating changes to the update manager, build scripts, or packaging logic.
---

# Verify grokbot-linux

This skill verifies the **grokbot-linux** update manager and build system - a CLI tool that packages Cursor's Grok Bot for Linux distributions (RPM, DEB, Arch). This is NOT the Grok Bot application itself, but rather the packaging and update infrastructure around it.

## Application Overview

**Surface:** CLI (bash scripts + Python utilities)
**Primary Interface:** `grokbot-update-manager` command + `make` targets
**No Authentication:** This is a system tool. Package installation requires OS-level `sudo`/`pkexec`, but all read-only operations and builds in test directories work unprivileged.

## Launch

The update manager and build system are script-based and don't require a daemon for testing. Each verification drive runs commands directly from the repository.

### Prerequisites

Ensure required tools are present:

```bash
bash -c 'for cmd in bash python3 curl make tar unzip xz dpkg-deb ar rpmbuild desktop-file-validate git; do command -v "$cmd" >/dev/null || { echo "missing: $cmd"; exit 1; }; done; echo "toolchain ready"'
```

### Test Environment Setup

Use environment variables to isolate state from the real system:

```bash
export VERIFICATION_RUN_ID="verify-$(date +%s)"
export GROKBOT_TEST_DIR="/tmp/grokbot-verify-${VERIFICATION_RUN_ID}"
export GROKBOT_STATE_DIR="${GROKBOT_TEST_DIR}/state"
export GROKBOT_CACHE_DIR="${GROKBOT_TEST_DIR}/cache"
export GROKBOT_CONFIG_DIR="${GROKBOT_TEST_DIR}/config"
export GROKBOT_APP_BIN="${GROKBOT_TEST_DIR}/fake-app-bin"
export GROKBOT_DIST_DIR="${GROKBOT_TEST_DIR}/dist"

mkdir -p "$GROKBOT_STATE_DIR" "$GROKBOT_CACHE_DIR" "$GROKBOT_CONFIG_DIR" "$GROKBOT_DIST_DIR"
touch "$GROKBOT_APP_BIN"
chmod +x "$GROKBOT_APP_BIN"
```

This setup:
- Creates isolated directories for state, cache, and config
- Avoids interfering with any installed grokbot-linux instance
- Prevents actual package installation (which requires root)
- Allows all commands to run unprivileged

### Readiness Signal

The update manager is ready when:
1. Required tools are installed (checked above)
2. Test directories exist
3. Scripts are executable

Verify readiness:

```bash
bash scripts/update-manager.sh --help | head -n1 | grep -q "usage: grokbot-update-manager"
echo $?  # Should print 0
```

### Auth Bypass Strategy

**No application login exists.** This is a CLI tool for package management. The only "auth" is OS-level privilege escalation for package installation.

**Bypass approach:**
- Use isolated test directories (via env vars) so privileged operations are never needed
- Test read-only commands: `status`, `diagnose`, version detection
- Test build logic with `GROKBOT_DIST_DIR` override
- Skip actual package installation (requires root/pkexec)
- Mock the installed app binary with a fake executable

This lets us verify all core functionality without sudo/pkexec.

## Doctor

Before driving features, verify the test environment is properly isolated and functional:

```bash
# Check test directories are created and isolated
test -d "$GROKBOT_STATE_DIR" || { echo "FAIL: state dir missing"; exit 1; }
test -d "$GROKBOT_CACHE_DIR" || { echo "FAIL: cache dir missing"; exit 1; }
test -d "$GROKBOT_CONFIG_DIR" || { echo "FAIL: config dir missing"; exit 1; }

# Verify we're not using system directories
echo "$GROKBOT_STATE_DIR" | grep -q "/tmp/grokbot-verify-" || { echo "FAIL: not using test dir"; exit 1; }

# Check fake app binary exists
test -x "$GROKBOT_APP_BIN" || { echo "FAIL: fake app binary not executable"; exit 1; }

# Verify scripts are present and parseable
bash -n scripts/update-manager.sh || { echo "FAIL: update-manager.sh has syntax errors"; exit 1; }
bash -n scripts/detect-version.sh || { echo "FAIL: detect-version.sh has syntax errors"; exit 1; }

# Confirm Python utilities are importable
python3 -m py_compile scripts/lib/update_state.py || { echo "FAIL: update_state.py has errors"; exit 1; }
python3 -m py_compile scripts/lib/feed.py || { echo "FAIL: feed.py has errors"; exit 1; }

echo "✓ Doctor check passed - test environment ready"
```

## Drive

### Harness: Shell Commands + Output Capture

The test harness uses direct bash command execution and output validation. No GUI, no browser, no click automation needed.

**Stable command patterns:**

1. **Status and diagnostic commands:**
   ```bash
   bash scripts/update-manager.sh status
   bash scripts/update-manager.sh status --json
   bash scripts/update-manager.sh diagnose
   bash scripts/update-manager.sh diagnose --json
   ```

2. **Version detection:**
   ```bash
   bash scripts/detect-version.sh
   ```

3. **Test suite (existing tests):**
   ```bash
   bash tests/test-detect-version.sh
   bash tests/test-update-manager.sh
   ```

4. **Build system (requires large download, use sparingly):**
   ```bash
   # Detect without building
   bash scripts/detect-version.sh
   
   # Build validation (metadata only, no actual build)
   make help
   ```

**Selectors/Commands from Codebase:**
- `status` - show persisted state
- `diagnose` - add paths and liveness checks
- `--json` - machine-readable output
- `GROKBOT_STATE_DIR`, `GROKBOT_CACHE_DIR` - env var overrides for isolation

### Example Drive Sequence

```bash
# 1. Query status
STATUS_OUT=$(bash scripts/update-manager.sh status 2>&1)
echo "$STATUS_OUT"

# 2. Get diagnostic info (JSON format for validation)
DIAG_JSON=$(bash scripts/update-manager.sh diagnose --json 2>&1)
echo "$DIAG_JSON"

# 3. Run existing test suite
bash tests/test-detect-version.sh
bash tests/test-update-manager.sh

# 4. Check state file was created
test -f "${GROKBOT_STATE_DIR}/state.json" && echo "✓ State file created"
```

## Evidence

### What to Capture

1. **Command outputs** - stdout/stderr from update-manager commands
2. **State files** - JSON state in `$GROKBOT_STATE_DIR/state.json`
3. **Test results** - exit codes and output from test suite
4. **Directory structure** - verify test artifacts are created in correct locations

### Proof Standards

- **Real user path:** Execute actual commands from the repo (not mocked)
- **Action + resulting state:** Capture command output AND check state file/directory changes
- **Side effects:** Verify state.json contains expected fields after status/diagnose
- **No mocks at boundaries:** Use real scripts, real Python, real bash - only mock the installed package location

### Where Evidence Goes

```
/opt/cursor/artifacts/grokbot-verify-${VERIFICATION_RUN_ID}/
  ├── status-output.txt
  ├── diagnose-output.json
  ├── test-detect-version.log
  ├── test-update-manager.log
  ├── state-snapshot.json
  └── doctor-check.log
```

Create artifacts directory:

```bash
ARTIFACTS_DIR="/opt/cursor/artifacts/grokbot-verify-${VERIFICATION_RUN_ID}"
mkdir -p "$ARTIFACTS_DIR"
```

Save evidence:

```bash
# Status output
bash scripts/update-manager.sh status 2>&1 | tee "${ARTIFACTS_DIR}/status-output.txt"

# Diagnose JSON
bash scripts/update-manager.sh diagnose --json 2>&1 | tee "${ARTIFACTS_DIR}/diagnose-output.json"

# Test results
bash tests/test-detect-version.sh 2>&1 | tee "${ARTIFACTS_DIR}/test-detect-version.log"
bash tests/test-update-manager.sh 2>&1 | tee "${ARTIFACTS_DIR}/test-update-manager.log"

# State file snapshot
if [ -f "${GROKBOT_STATE_DIR}/state.json" ]; then
  cp "${GROKBOT_STATE_DIR}/state.json" "${ARTIFACTS_DIR}/state-snapshot.json"
fi
```

## Cleanup

Remove only the test artifacts created during this verification run. NEVER delete the evidence in `/opt/cursor/artifacts/`.

```bash
# Only clean up the test directory, NOT the artifacts
if [ -n "$GROKBOT_TEST_DIR" ] && echo "$GROKBOT_TEST_DIR" | grep -q "^/tmp/grokbot-verify-"; then
  rm -rf "$GROKBOT_TEST_DIR"
  echo "✓ Cleaned up test directory: $GROKBOT_TEST_DIR"
else
  echo "⚠ Refusing to clean up unexpected directory: $GROKBOT_TEST_DIR"
fi

# Unset environment variables
unset GROKBOT_TEST_DIR GROKBOT_STATE_DIR GROKBOT_CACHE_DIR GROKBOT_CONFIG_DIR
unset GROKBOT_APP_BIN GROKBOT_DIST_DIR VERIFICATION_RUN_ID

# Verify artifacts still exist
test -d "/opt/cursor/artifacts" && ls -lh /opt/cursor/artifacts/grokbot-verify-*/
```

## Helpers

No additional helper scripts needed - all functionality is in the existing repository scripts.

## Notes for Later Agents

1. **Do not download the upstream .deb** unless explicitly testing the port script. The .deb is ~110 MB and takes time. Use the existing test suite which mocks version detection.

2. **No package installation testing** without explicit user approval and root access. The skill tests everything up to the `install` step.

3. **Parallel runs:** The `VERIFICATION_RUN_ID` timestamp ensures multiple verification runs don't collide.

4. **Test data location:** Existing tests use fixtures and mock data. Don't hit the real Cursor update feeds unless testing live detection with `LIVE_DETECT=1`.

5. **Read the test files first:** `tests/test-update-manager.sh` and `tests/test-detect-version.sh` show the canonical way to test this tool.
