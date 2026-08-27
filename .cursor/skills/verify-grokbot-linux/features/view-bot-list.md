# View Bot List

Display all Bots (AI agents) on your account's shared cloud computer. This is the authenticated landing screen and validates session persistence.

## Sub-features

- Display list of all created Bots
- Show bot names, status (active/idle), and last activity
- Empty state message if no bots exist
- Click bot to open detail view or chat thread
- Visual indication of bot health/status

## How to get to it (user POV)

**Prerequisites:** Already logged in (seeded session loaded successfully)

The bot list IS the default authenticated landing screen:

1. Launch app: `grok-bot-linux`
2. If session is valid → Bot list appears immediately
3. If session expired → Login form appears (Doctor should detect this)

From any other screen in the app:
- Click "Home" / "Bots" in navigation
- Or press hotkey (if available)

## Driving it with `computerUse`

```python
# 1. App already launched (from Launch step)

# 2. Take screenshot
screenshot = computer_use.screenshot()

# 3. Validate bot list is visible
# Look for:
# - List of bot names
# - OR "Create your first Bot" empty state message
# - Header/title containing "Bots" or "Your Bots"

# 4. Check for login form (session validation)
if screenshot_contains_login_form(screenshot):
    report("FAIL: Session expired - login form visible instead of bot list")
    return BLOCKED

# 5. Success: Bot list visible
report("✓ Bot list displayed - authenticated session confirmed")

# 6. Count visible bots (optional)
# Use OCR or pattern matching to count bot entries

# 7. Capture evidence
save_screenshot(screenshot, "bot-list-authenticated.png")
```

## Evidence

- Screenshot showing bot list (even if empty)
- Absence of login form confirms authentication worked
- Bot names and status visible (if any bots exist)

## Gotchas

1. **Empty list on first run:** If no bots created yet, list will be empty with "Create your first Bot" message. This is still a PASS (proves authentication worked).

2. **Session expiry detection:** This feature is actually the PRIMARY session validator. If login form appears instead of bot list, session has expired.

3. **Loading state:** Bot list may briefly show loading spinner on first load. Wait 1-2 seconds before capturing screenshot.

4. **Network dependency:** Fetching bot list requires cloud service connection. Offline = error message or empty list.
