# Bot Settings

View and configure settings for an existing Bot (name, description, role, permissions, etc.). Validates detail views and configuration UI.

## Sub-features

- View bot details (name, description, created date)
- Edit bot name or description
- View or change bot role/personality
- See bot's recent activity
- Delete bot (if supported)
- Pause or resume bot (if supported)

## How to get to it (user POV)

**Prerequisites:** Already logged in, at least one Bot exists

From bot list or chat thread:

1. Click bot name or "..." menu next to bot
2. Select "Settings" or "Bot Details"
3. OR right-click bot name → "Settings"
4. Settings panel or modal appears

## Driving it with `computerUse`

```python
# 1. From bot list
screenshot_1 = computer_use.screenshot()

# 2. Right-click or click menu on a bot
computer_use.right_click_text("Verification Bot")
# OR click three-dot menu next to bot name

# 3. Click "Settings" in context menu
computer_use.click_text("Settings")

# 4. Wait for settings panel
time.sleep(1)
screenshot_2 = computer_use.screenshot()
# Verify: Settings view with bot details

# 5. Capture evidence
# Show bot name, description, and available options
```

## Evidence

- Screenshot of bot settings panel
- Bot details visible
- Configuration options present

## Gotchas

1. **Access method varies:** Settings may be in right-click menu, three-dot menu, or top-right when bot is selected.

2. **Modal vs panel:** May be modal overlay or right sidebar.

3. **Read-only vs editable:** Some fields may be view-only, others editable. Don't require editing for basic verification.
