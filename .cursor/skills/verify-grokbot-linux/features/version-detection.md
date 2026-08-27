# Version Detection

Detect the latest Grok Bot version and build ID from Cursor's update feeds. Compares against currently installed version to determine if an update is available.

## Sub-features

- Parse Cursor darwin/win32 update feed JSON
- Reconstruct linux-x64 .deb URL from build ID
- Compare against installed version and build ID
- Output machine-readable version metadata
- Validate feed response format
- Handle version pinning

## How to get to it (user POV)

From a checkout of the grokbot-linux repository:

```bash
# Detect latest version from live Cursor feeds
bash scripts/detect-version.sh

# Pin to specific version (validates against feed)
bash scripts/detect-version.sh 0.24.0

# Use in update manager
grokbot-update-manager check-now
```

From the Makefile:

```bash
make detect
```

## Driving it with shell commands

### Basic Detection (uses mocked feed for testing)

```bash
# With current version mocked to force "new" detection
export GROKBOT_CURRENT_VERSION="0.0.1"
export GROKBOT_CURRENT_BUILD_ID="0000000000000000000000000000000000000000"

OUTPUT=$(bash scripts/detect-version.sh 2>&1)
echo "$OUTPUT"

# Verify output format
echo "$OUTPUT" | grep -q '^version='
echo "$OUTPUT" | grep -q '^build_id='
echo "$OUTPUT" | grep -q '^deb_url='
echo "$OUTPUT" | grep -q '^is_new='
```

### Feed Parsing (isolated Python utility test)

```bash
# Test feed.py with fixture data
FIXTURE='{"url":"https://downloads.cursor.com/grokbot/stable/302d75da596fc8d11ee0446a19b31c33c6676c2c/darwin/arm64/Cursor-darwin-arm64.zip","name":"0.24.0"}'

echo "$FIXTURE" | python3 scripts/lib/feed.py

# Expected output:
# version=0.24.0
# build_id=302d75da596fc8d11ee0446a19b31c33c6676c2c
# download_base=https://downloads.cursor.com/grokbot/stable
# deb_url=https://downloads.cursor.com/grokbot/stable/302d75da596fc8d11ee0446a19b31c33c6676c2c/linux/x64/Grok_Bot_0.24.0.deb
```

### Live Feed Detection (requires network)

```bash
# Only use this when testing against real Cursor feeds
# This makes a network request and may be slow
export LIVE_DETECT=1
bash scripts/detect-version.sh

# Should return real version like:
# version=0.24.0
# build_id=<40-char-hex-sha>
# deb_url=https://downloads.cursor.com/grokbot/stable/<sha>/linux/x64/Grok_Bot_<version>.deb
# is_new=true|false
```

### Validation (run existing tests)

```bash
# Comprehensive test suite for version detection
bash tests/test-detect-version.sh

# Look for:
# - "ok" lines for passing tests
# - Exit code 0 for overall success
echo "Exit code: $?"
```

## Evidence to Capture

1. **Command output** - full stdout/stderr from detect-version.sh
2. **Parsed fields** - verify all expected fields are present (version, build_id, deb_url, is_new)
3. **Test suite results** - output from test-detect-version.sh
4. **Feed parsing** - output from direct feed.py invocation with fixture

Save as:
```bash
ARTIFACTS_DIR="/opt/cursor/artifacts/grokbot-verify-${VERIFICATION_RUN_ID}"
bash scripts/detect-version.sh 2>&1 | tee "${ARTIFACTS_DIR}/version-detection-basic.txt"
bash tests/test-detect-version.sh 2>&1 | tee "${ARTIFACTS_DIR}/version-detection-tests.txt"
```

## Gotchas

1. **Live feed rate limiting:** Cursor may rate-limit or change feed endpoints. Use mocked data for most tests.

2. **Version format:** Version must match `X.Y.Z` format. The script validates this with regex.

3. **Build ID format:** Must be exactly 40 hex characters (SHA-1 hash format).

4. **Network dependency:** Live detection requires HTTPS access to downloads.cursor.com. Test suite uses fixtures to avoid this.

5. **Linux feed is empty:** The detection script reads darwin/win32 feeds and reconstructs the linux URL, because Cursor's linux feed doesn't populate the version field.

6. **Pinned version mismatch:** If you pin a version that doesn't match the live feed's build ID, the script exits with error. This prevents installing mismatched version/build pairs.

7. **Current version environment:** The script reads `BUILD_ID` and `VERSION` files from the repo, or uses `GROKBOT_CURRENT_VERSION` and `GROKBOT_CURRENT_BUILD_ID` env vars if set. For testing "is_new" logic, mock these to force a version comparison.
