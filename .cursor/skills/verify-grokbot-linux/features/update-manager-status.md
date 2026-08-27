# Update Manager Status (Secondary/CLI Feature)

Display the current state of the update manager CLI tool - installed version, candidate updates, and package paths. This is a **secondary feature** for testing the packaging infrastructure, not the core Grok Bot app.

## Sub-features

- Show installed version and build ID
- Display candidate update (if prepared)
- Report ready-to-install package path
- Show rollback package path (if available)
- Display last check timestamp
- Output human-readable or JSON format

## How to get to it (user POV)

From terminal (does not require Grok Bot app to be running):

```bash
# Human-readable status
grokbot-update-manager status

# Machine-readable JSON
grokbot-update-manager status --json
```

From repository during development:

```bash
bash scripts/update-manager.sh status
bash scripts/update-manager.sh status --json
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

# Expected output:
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
echo "$JSON_STATUS" | python3 -m json.tool

# Verify JSON is valid
echo "$JSON_STATUS" | grep -q '"status":'
```

## Evidence

- Human-readable status output
- JSON status with all fields
- State file snapshot

## Gotchas

See [status-reporting.md](./status-reporting.md) for detailed gotchas. This is the same CLI tool, now marked as secondary since the PRIMARY verification target is the desktop app UI, not the updater.
