# Status Reporting

Display the current state of the update manager, including installed version, candidate update, and package paths. Shows both human-readable text and machine-parseable JSON formats.

## Sub-features

- Show installed version and build ID
- Display candidate update (if prepared)
- Report ready-to-install package path
- Show rollback package path (if available)
- Display last check timestamp
- Output human-readable or JSON format
- Initialize state file on first run

## How to get to it (user POV)

After installing grokbot-linux from a package:

```bash
# Human-readable status
grokbot-update-manager status

# Machine-readable JSON
grokbot-update-manager status --json
```

From the repository during development:

```bash
bash scripts/update-manager.sh status
bash scripts/update-manager.sh status --json
```

Status is also embedded in the output of:

```bash
grokbot-update-manager diagnose
```

## Driving it with shell commands

### Basic Status (isolated test environment)

```bash
# Set up isolated test environment
export GROKBOT_STATE_DIR="/tmp/grokbot-verify-$$/state"
export GROKBOT_CACHE_DIR="/tmp/grokbot-verify-$$/cache"
export GROKBOT_CONFIG_DIR="/tmp/grokbot-verify-$$/config"
export GROKBOT_APP_BIN="/tmp/fake-grok-bot-bin"

mkdir -p "$GROKBOT_STATE_DIR" "$GROKBOT_CACHE_DIR" "$GROKBOT_CONFIG_DIR"
touch "$GROKBOT_APP_BIN"

# Run status command
bash scripts/update-manager.sh status

# Expected output format:
# status: idle
# installed: X.Y.Z (build_id or no build id)
# candidate: - (-)
# package: -
# rollback: -
# last check: -
```

### JSON Status

```bash
JSON_STATUS=$(bash scripts/update-manager.sh status --json)
echo "$JSON_STATUS"

# Verify JSON is valid
echo "$JSON_STATUS" | python3 -m json.tool

# Check required fields
echo "$JSON_STATUS" | grep -q '"status":'
echo "$JSON_STATUS" | grep -q '"installed_version":'
```

### Status After State Modification

```bash
# Initialize state file
python3 scripts/lib/update_state.py init "${GROKBOT_STATE_DIR}/state.json" >/dev/null

# Merge in a candidate update
echo '{"status":"ready_to_install","candidate_version":"0.99.0","candidate_build_id":"abcd1234"}' | \
  python3 scripts/lib/update_state.py merge "${GROKBOT_STATE_DIR}/state.json" >/dev/null

# Query status - should show the candidate
bash scripts/update-manager.sh status

# Verify candidate appears in output
bash scripts/update-manager.sh status | grep -q "candidate: 0.99.0"
```

### Status Fields Validation

```bash
# Get JSON status
STATUS_JSON=$(bash scripts/update-manager.sh status --json)

# Extract and validate each field
python3 <<PYEOF
import json, sys
data = json.loads('''$STATUS_JSON''')

# Required fields
assert "status" in data, "Missing status field"
assert "installed_version" in data, "Missing installed_version"

# Status should be valid enum
valid_statuses = ["idle", "checking_upstream", "building_package", 
                  "ready_to_install", "installing", "failed", 
                  "waiting_for_app_exit", "installed"]
if data["status"] not in valid_statuses:
    print(f"Warning: unexpected status '{data['status']}'", file=sys.stderr)

print("✓ Status JSON structure valid")
PYEOF
```

## Evidence to Capture

1. **Human-readable status output** - text format for user review
2. **JSON status** - machine-parseable format
3. **State file contents** - the underlying state.json
4. **Before/after states** - status after modifying state file

Save as:
```bash
ARTIFACTS_DIR="/opt/cursor/artifacts/grokbot-verify-${VERIFICATION_RUN_ID}"

# Capture both formats
bash scripts/update-manager.sh status 2>&1 | tee "${ARTIFACTS_DIR}/status-human.txt"
bash scripts/update-manager.sh status --json 2>&1 | tee "${ARTIFACTS_DIR}/status-json.txt"

# Save underlying state file
cp "${GROKBOT_STATE_DIR}/state.json" "${ARTIFACTS_DIR}/state-file-snapshot.json"
```

## Gotchas

1. **State file initialization:** First run creates `state.json` with default "idle" status. If the file is missing or invalid, status command initializes it.

2. **Installed version detection priority:**
   - First tries `grokbot_installed_upstream_version` function (if from package)
   - Falls back to `rpm -q grokbot-linux` on RPM systems
   - Falls back to `VERSION` file in builder root
   - Finally reports "unknown" if none work

3. **Build ID file:** Reads from `/usr/share/grok-bot-linux/BUILD_ID` if installed, or repo's `BUILD_ID` file during development.

4. **Refresh on every status call:** The status command calls `refresh_installed_facts` which re-reads version/build_id and merges into state. This ensures installed_version is always current.

5. **Environment variable overrides:** Status respects:
   - `GROKBOT_STATE_DIR` - where state.json lives
   - `GROKBOT_APP_BIN` - path to check for running app
   - `GROKBOT_APP_BUILD_ID_FILE` - alternate BUILD_ID location

6. **JSON fields may be null:** Fields like `candidate_version`, `package_path`, `rollback_package_path`, `error_message` are null when not applicable. The Python state.py uses `None` which becomes `null` in JSON.

7. **Test mode isolation:** When testing with custom `GROKBOT_STATE_DIR`, status won't see the system installation. This is intentional for test isolation.

8. **Pretty-printed JSON:** The `--json` flag outputs pretty-printed JSON (via `json.dump(..., indent=2)`) for human readability. Pipe through `jq -c` if you need compact JSON.
