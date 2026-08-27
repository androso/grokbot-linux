# Diagnostics

Comprehensive system and environment check that extends status reporting with paths, liveness, configuration, and package readiness information.

## Sub-features

- All status fields (installed/candidate versions)
- Manager script path and builder root location
- App binary path and running state
- Update source (always "feed" for grokbot-linux)
- Poll interval configuration
- State and cache directory locations
- JSON and human-readable output formats

## How to get to it (user POV)

After installing grokbot-linux:

```bash
# Human-readable diagnostics
grokbot-update-manager diagnose

# Machine-readable JSON
grokbot-update-manager diagnose --json
```

From the repository:

```bash
bash scripts/update-manager.sh diagnose
bash scripts/update-manager.sh diagnose --json
```

Diagnostics are useful for:
- Troubleshooting update failures
- Verifying configuration
- Checking if the app is currently running
- Confirming paths before filing bug reports

## Driving it with shell commands

### Basic Diagnostics (isolated test environment)

```bash
# Set up test environment
export GROKBOT_STATE_DIR="/tmp/grokbot-verify-$$/state"
export GROKBOT_CACHE_DIR="/tmp/grokbot-verify-$$/cache"
export GROKBOT_CONFIG_DIR="/tmp/grokbot-verify-$$/config"
export GROKBOT_APP_BIN="/tmp/fake-grok-bot-bin"

mkdir -p "$GROKBOT_STATE_DIR" "$GROKBOT_CACHE_DIR" "$GROKBOT_CONFIG_DIR"
touch "$GROKBOT_APP_BIN"

# Run diagnose
bash scripts/update-manager.sh diagnose

# Expected output includes:
# - All status fields (see status-reporting.md)
# - manager: /path/to/update-manager.sh
# - builder: /path/to/repo (or "missing" if not from checkout)
# - app bin: /tmp/fake-grok-bot-bin
# - app running: false
# - source: feed
# - poll seconds: 21600
# - state dir: /tmp/grokbot-verify-.../state
# - cache dir: /tmp/grokbot-verify-.../cache
```

### JSON Diagnostics

```bash
DIAG_JSON=$(bash scripts/update-manager.sh diagnose --json)
echo "$DIAG_JSON"

# Validate JSON structure
echo "$DIAG_JSON" | python3 -m json.tool

# Check for diagnose-specific fields
echo "$DIAG_JSON" | grep -q '"diagnose"'
echo "$DIAG_JSON" | grep -q '"manager"'
echo "$DIAG_JSON" | grep -q '"app_running"'
```

### Verify Running App Detection

```bash
# Diagnose should show app_running: false initially
bash scripts/update-manager.sh diagnose | grep -q "app running: false"

# The app_is_running() function checks /proc/[0-9]*/exe for $APP_BIN
# With our fake bin that's never actually running, it should always be false

# You can verify the logic manually:
export GROKBOT_APP_BIN="/usr/bin/bash"  # Use bash as stand-in
# Now if you run diagnose while bash is running (it always is), 
# it might detect it - but this is just for demonstration
```

### Configuration Loading

```bash
# Create custom config
cat > "${GROKBOT_CONFIG_DIR}/config" <<EOF
poll_seconds=3600
auto_install_on_app_exit=false
EOF

# Diagnose should show custom poll interval
bash scripts/update-manager.sh diagnose | grep "poll seconds: 3600"

# JSON format
bash scripts/update-manager.sh diagnose --json | grep -q '"poll_seconds": 3600'
```

### Full Field Validation

```bash
DIAG_JSON=$(bash scripts/update-manager.sh diagnose --json)

python3 <<PYEOF
import json
data = json.loads('''$DIAG_JSON''')

# Status fields (from status command)
assert "status" in data
assert "installed_version" in data

# Diagnose-specific fields
assert "diagnose" in data
diag = data["diagnose"]

required_diag_fields = [
    "manager",
    "builder_root",
    "app_bin", 
    "app_running",
    "source",
    "poll_seconds",
    "state_dir",
    "cache_dir"
]

for field in required_diag_fields:
    assert field in diag, f"Missing diagnose field: {field}"
    
print("✓ All diagnostic fields present")
print(f"  Manager: {diag['manager']}")
print(f"  App binary: {diag['app_bin']}")
print(f"  App running: {diag['app_running']}")
print(f"  Poll interval: {diag['poll_seconds']}s")
PYEOF
```

## Evidence to Capture

1. **Human-readable diagnostics** - full text output
2. **JSON diagnostics** - structured diagnostic data
3. **Configuration file** - if custom config was created
4. **Field validation** - confirmation all required fields exist

Save as:
```bash
ARTIFACTS_DIR="/opt/cursor/artifacts/grokbot-verify-${VERIFICATION_RUN_ID}"

# Both output formats
bash scripts/update-manager.sh diagnose 2>&1 | tee "${ARTIFACTS_DIR}/diagnose-human.txt"
bash scripts/update-manager.sh diagnose --json 2>&1 | tee "${ARTIFACTS_DIR}/diagnose-json.txt"

# Config file if exists
if [ -f "${GROKBOT_CONFIG_DIR}/config" ]; then
  cp "${GROKBOT_CONFIG_DIR}/config" "${ARTIFACTS_DIR}/config-snapshot.txt"
fi
```

## Gotchas

1. **Builder root detection:** The script searches multiple locations:
   - `/usr/share/grok-bot-linux/update-builder` (from package install)
   - Relative to the script location (from repo checkout)
   - May report "missing" if not found, which is normal outside a full install

2. **App running detection:** Scans `/proc/[0-9]*/exe` symlinks looking for exact match to `$APP_BIN`. Won't detect the app if:
   - Launched with a different wrapper/symlink
   - Running under a different binary path
   - Using snap/flatpak/container (different mount namespaces)

3. **Config file precedence:** Environment variables override config file:
   - `GROKBOT_POLL_SECONDS` overrides `poll_seconds` in config
   - `GROKBOT_AUTO_INSTALL_ON_APP_EXIT` overrides `auto_install_on_app_exit`

4. **JSON nesting:** The JSON output has two levels:
   - Top level: status fields from state.json
   - `diagnose` nested object: diagnostic-specific fields
   
   This differs from `status --json` which only has the top level.

5. **Source field:** Always reports `"source": "feed"` because grokbot-linux only supports Cursor's update feeds. There's no GitHub RPM source (that was removed in earlier versions).

6. **Poll seconds default:** If no config file and no env var, defaults to `21600` (6 hours).

7. **Paths from repo vs package:**
   - From repo: manager points to `scripts/update-manager.sh`, builder_root is the repo
   - From package: manager is `/usr/bin/grokbot-update-manager`, builder is `/usr/share/grok-bot-linux/update-builder`

8. **State initialization:** Like `status`, running `diagnose` initializes state.json if it doesn't exist, then adds installed version facts.
