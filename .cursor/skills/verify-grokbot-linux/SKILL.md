---
name: verify-grokbot-linux
description: Launch and verify the Grok Bot desktop app UI (Electron-based AI agent product). Tests behind-login features like creating agents after bypassing the Cursor/Grok auth screen using a seeded session profile. Use when validating packaging changes don't break core product functionality.
---

# Verify Grok Bot Linux Desktop App

This skill verifies the **Grok Bot desktop application** - an Electron-based AI agent product where users create "Bots" (AI teammates) that work on persistent cloud computers. This repo packages the upstream Cursor Grok Bot for Linux.

## Application Overview

**Surface:** Desktop GUI (Electron app)  
**Primary Interface:** Graphical UI with login screen, bot creation, chat threads, settings  
**Authentication:** Requires paid Cursor/Grok subscription (Cursor Ultra, SuperGrok Heavy, or Cursor Teams Premium)  
**Product:** Users create named "Bots" that sign into apps, run workflows, and complete tasks 24/7 on a shared cloud computer

## Launch

### Prerequisites

The Grok Bot app must be built and installed before verification:

```bash
# Build and install from this repo
make bootstrap-native  # First time: install tools + build + install
# OR
make install-native    # If tools already present

# Verify installation
which grok-bot-linux   # Should return /usr/bin/grok-bot-linux
test -x /usr/share/grok-bot-linux/grok-bot.bin && echo "Binary installed"
```

### Session Profile Locations (Electron Standard)

The app stores authentication in an Electron user data directory. Typical locations:

```bash
# Most likely (package.json name is "sand")
~/.config/sand/

# Or possibly
~/.config/grok-bot/
~/.config/grok-bot-linux/
```

The session profile contains:
- IndexedDB or Local Storage with auth tokens
- Cookies for cursor.com / x.ai domains  
- User preferences and cached data
- Logged-in account info

### Auth Bypass Strategy: Seeded Session Reuse

**Problem:** Fresh app launch shows Cursor/Grok login screen. Behind-login features (create agent, view bots, etc.) cannot be tested without a valid paid session.

**Solution:** One-time manual login, then reuse the persisted profile directory.

#### Initial Session Seed (One-Time, Human Required)

1. **Human with paid account logs in once:**
   ```bash
   # Launch app normally
   grok-bot-linux
   
   # Human clicks through login:
   # - Enter Cursor/Grok email
   # - Complete auth (OAuth, password, 2FA if enabled)
   # - Wait for home screen / bot list to appear
   # - Close app
   ```

2. **Locate and back up the session profile:**
   ```bash
   # Find the profile directory
   find ~/.config -name "sand" -o -name "grok-bot*" -type d
   
   # Example: ~/.config/sand/
   # Back up the authenticated profile
   tar -czf /opt/cursor/grokbot-seeded-session.tar.gz -C ~/.config sand/
   
   # Or copy to shared location
   cp -a ~/.config/sand /opt/cursor/grokbot-session-template/
   ```

3. **Verify the session is authenticated:**
   ```bash
   # Launch app with existing profile
   grok-bot-linux
   
   # Check: Does it open directly to the home/bot list screen?
   # Or does it show the login form again?
   # A valid session should skip login and show authenticated UI
   ```

#### Verification Runs (Reuse Seeded Session)

Before each verification drive, restore the seeded session:

```bash
# Restore backed-up session
rm -rf ~/.config/sand
tar -xzf /opt/cursor/grokbot-seeded-session.tar.gz -C ~/.config/

# Or copy from template
rm -rf ~/.config/sand
cp -a /opt/cursor/grokbot-session-template/ ~/.config/sand

# Launch app - should now skip login
grok-bot-linux
```

**Important:** 
- Never commit session files to git (contains auth tokens)
- Session may expire after 30-90 days depending on token lifetime
- If Doctor detects expired session, re-seed using the manual login flow

### Launch the App

```bash
# In a tmux session (app is long-running GUI)
SESSION_NAME="grokbot-verify"
tmux -f /exec-daemon/tmux.portal.conf has-session -t "=$SESSION_NAME" 2>/dev/null || \
  tmux -f /exec-daemon/tmux.portal.conf new-session -d -s "$SESSION_NAME" -c "$PWD" -- "${SHELL:-zsh}" -l

# Launch the app
tmux -f /exec-daemon/tmux.portal.conf send-keys -t "$SESSION_NAME:0.0" 'grok-bot-linux' C-m
```

### Readiness Signal

The app is ready when:
1. Process is running (`pgrep -f grok-bot.bin`)
2. Window appears on display
3. UI has loaded (check via `computerUse` subagent screenshot)
4. If session is valid: bot list / home screen visible
5. If session expired: login form visible (re-seed required)

## Doctor

Verify the environment and session state before driving features:

```bash
# 1. Check app is installed
test -x /usr/share/grok-bot-linux/grok-bot.bin || { echo "FAIL: app not installed"; exit 1; }
echo "✓ Grok Bot binary installed"

# 2. Check profile directory exists and has session data
SESSION_DIR=$(find ~/.config -name "sand" -o -name "grok-bot" -type d | head -1)
test -d "$SESSION_DIR" || { echo "FAIL: no session profile found"; exit 1; }
echo "✓ Session profile directory exists: $SESSION_DIR"

# Check for session artifacts (IndexedDB, cookies, storage)
test -d "$SESSION_DIR/IndexedDB" -o -d "$SESSION_DIR/Local Storage" -o -f "$SESSION_DIR/Cookies" || \
  { echo "WARN: session directory exists but may be empty (no IndexedDB/cookies)"; }

# 3. Check app process is running
pgrep -f "grok-bot.bin" >/dev/null || { echo "FAIL: app not running"; exit 1; }
echo "✓ Grok Bot process running (PID: $(pgrep -f grok-bot.bin))"

# 4. Verify authentication state via UI (requires computerUse)
# Take screenshot and check for:
# - Login form visible = session expired, re-seed needed
# - Bot list / home screen visible = authenticated, ready to drive features

echo "✓ Doctor checks passed - ready for authentication verification"
echo "  Next: Use computerUse to screenshot and confirm logged-in state"
```

**Authentication State Check (via `computerUse` subagent):**

```python
# In computerUse session:
# 1. Take screenshot
# 2. Look for login indicators:
#    - Login form with email input = NOT authenticated
#    - "Create a Bot" button, bot list, or home screen = authenticated
# 3. If login form visible, report: "Session expired, re-seed required"
# 4. If home screen visible, report: "✓ Authenticated, ready to test features"
```

## Drive

### Harness: `computerUse` Subagent (GUI Automation)

The Grok Bot app is a desktop GUI, so we use the `computerUse` subagent for interaction. The harness:
- Opens the app (already launched in tmux)
- Takes screenshots to confirm UI state  
- Clicks buttons, fills forms, navigates screens
- Captures evidence of feature functionality

**Stable UI Selectors/Patterns:**
- "Create a Bot" / "New Bot" button (main action)
- Bot list / home screen (authenticated landing)
- Chat thread interface (message a bot)
- Settings / profile menu
- "Sign in" / "Log in" button (if session expired)

### Example Drive Sequence: Create an Agent

```python
# Use computerUse subagent to:

1. Confirm authenticated state
   - Screenshot shows bot list or home screen (not login form)
   - If login form visible: STOP, report "Session expired, re-seed required"

2. Click "Create a Bot" or "New Bot" button
   - May be in top-right, sidebar, or center of home screen

3. Fill bot creation form
   - Name: "Test Bot" or "Verification Bot"
   - Optional: description, role, initial instructions
   
4. Click "Create" / "Done" / "Save" button

5. Verify bot appears in bot list
   - Screenshot shows new bot in the list
   - Or bot detail page opened

6. Capture evidence
   - Screenshot of bot list with new bot
   - Bot detail screen
   
7. Clean up (optional)
   - Delete test bot if UI allows
   - Or leave it (harmless test artifact)
```

**Other Behind-Login Features to Drive:**
- View bot list
- Open existing bot thread
- Send message to a bot
- Access settings / account info
- Create a workflow / skill

## Evidence

### What to Capture

1. **Pre-flight screenshot** - app launched, authenticated state confirmed (bot list visible)
2. **Feature interaction** - screenshots of each step (click Create Bot, fill form, etc.)
3. **Success confirmation** - new bot in list, feature working
4. **Post-feature state** - app still stable after feature use

### Proof Standards

- **Real user path:** Actual GUI interaction via `computerUse`, not mocked
- **Authentication bypassed:** Start from authenticated state (no clicking through login)
- **Action + resulting state:** Screenshot button click AND resulting screen
- **Side effects:** Verify bot appears in list after creation

### Where Evidence Goes

```bash
ARTIFACTS_DIR="/opt/cursor/artifacts/grokbot-verify-$(date +%s)"
mkdir -p "$ARTIFACTS_DIR"
```

Save screenshots as:
```
$ARTIFACTS_DIR/
  01-app-launched-authenticated.png
  02-click-create-bot.png
  03-fill-bot-form.png
  04-bot-created-in-list.png
  05-final-state.png
```

Save logs:
```bash
# Terminal output from app launch
tmux -f /exec-daemon/tmux.portal.conf capture-pane -t grokbot-verify:0.0 -p > \
  "$ARTIFACTS_DIR/app-launch-log.txt"
```

## Cleanup

After verification, leave the app running (do NOT kill it). Evidence must be preserved.

```bash
# Do NOT kill the app - it's a long-running product
# Do NOT delete evidence artifacts

# If you must stop the app for cleanup:
# 1. Close it gracefully via UI (File > Quit) or SIGTERM
pkill -TERM -f grok-bot.bin  # Only if required

# Wait for clean shutdown
sleep 2

# Verify artifacts still exist
ls -lh /opt/cursor/artifacts/grokbot-verify-*/
echo "✓ Evidence preserved"
```

**Session Profile:**
- Keep the seeded session at `/opt/cursor/grokbot-seeded-session.tar.gz` for future runs
- Do NOT commit it to git
- Document that it may need refresh if tokens expire

## Helpers

No additional helper scripts needed. All interaction via `computerUse` subagent.

## Notes for Later Agents

1. **Paid subscription required:** Grok Bot requires Cursor Ultra ($200/mo), SuperGrok Heavy (~$300/mo), or Cursor Teams Premium ($120/seat/mo). Without a valid paid account, you cannot complete the initial session seed.

2. **Session seeding is one-time:** After a human with a paid account logs in once and the profile is backed up, verification runs can reuse that session. Sessions typically last 30-90 days before re-auth is required.

3. **If session expired:** Doctor will detect this (screenshot shows login form instead of bot list). Report to user: "Grok Bot session expired. Re-seed required: human must log in manually, then back up ~/.config/sand/ again."

4. **Cannot test without session:** If the seeded session backup does not exist, mark behind-login features as **BLOCKED - requires paid Grok Bot subscription for initial session seed**. Still ship the skill; a machine with a valid session can run it.

5. **Packaging vs product:** This repo (grokbot-linux) packages the app. Verification tests the PRODUCT (Grok Bot features) to catch regressions from packaging/version changes. If "create agent" breaks after updating to a new upstream version, this skill should catch it.

6. **Update manager is secondary:** The updater CLI (`grokbot-update-manager status`) can still be tested as documented in the CLI features, but the PRIMARY verification target is the desktop app UI and behind-login features.

7. **Clean VM caveat:** On a fresh cloud agent VM without a seeded session and no paid account to seed one, you can:
   - Test that the app launches
   - Test that it shows the login form (expected without session)
   - Document what WOULD be tested if a session existed
   - Ship the skill for use on machines with access
