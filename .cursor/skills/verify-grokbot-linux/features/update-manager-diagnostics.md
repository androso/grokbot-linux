# Update Manager Diagnostics (Secondary/CLI Feature)

Comprehensive system checks and configuration validation for the update manager daemon. This is a **secondary feature** for testing packaging infrastructure.

## Sub-features

- All status fields (installed/candidate versions)
- Manager script path and builder root location
- App binary path and running state
- Update source (always "feed")
- Poll interval configuration
- State and cache directory locations
- JSON and human-readable output

## How to get to it (user POV)

From terminal:

```bash
# Human-readable diagnostics
grokbot-update-manager diagnose

# Machine-readable JSON
grokbot-update-manager diagnose --json
```

## Driving it with shell commands

```bash
# Set up test environment (same as update-manager-status)
export GROKBOT_STATE_DIR="/tmp/grokbot-verify-$$/state"
export GROKBOT_CACHE_DIR="/tmp/grokbot-verify-$$/cache"
export GROKBOT_CONFIG_DIR="/tmp/grokbot-verify-$$/config"
export GROKBOT_APP_BIN="/tmp/fake-grok-bot-bin"

mkdir -p "$GROKBOT_STATE_DIR" "$GROKBOT_CACHE_DIR" "$GROKBOT_CONFIG_DIR"
touch "$GROKBOT_APP_BIN"

# Run diagnose
bash scripts/update-manager.sh diagnose

# JSON format
bash scripts/update-manager.sh diagnose --json | python3 -m json.tool
```

## Evidence

- Diagnostic output showing all system checks
- JSON with diagnostic fields

## Gotchas

See [diagnostics.md](./diagnostics.md) for detailed info. Marked as secondary; PRIMARY features are the desktop app UI features.
