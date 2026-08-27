# Create an Agent

Create a new Bot (AI teammate) in the Grok Bot desktop app. This is the primary feature for verifying that packaging/version changes haven't broken core product functionality.

**Regression Risk:** If a new upstream Grok Bot version has binary incompatibilities, agent creation may silently fail. This feature test catches that.

## Sub-features

- Create a new named Bot (AI agent/teammate)
- Set bot name and optional description
- Assign bot role/personality (optional)
- Provide initial instructions (optional)
- Bot appears in account's bot list
- Bot is provisioned on the shared cloud computer
- Bot is immediately available for messaging

## How to get to it (user POV)

**Prerequisites:** Already logged in (seeded session, Doctor confirmed authenticated state)

From the **authenticated home screen** (bot list visible):

1. Look for "Create a Bot" or "New Bot" button
   - May be in top-right corner
   - Or center of empty bot list screen
   - Or in a sidebar/hamburger menu

2. Click the button to open bot creation form

3. Fill required fields:
   - **Name** (required): e.g. "Test Bot", "Verification Bot", "Inbox Helper"
   - **Description** (optional): e.g. "Bot for testing packaging changes"
   - **Role** (optional): Pre-defined roles like "Chief of Staff", "Researcher", "Support", or custom
   - **Initial instructions** (optional): Starting prompt or workflow

4. Click "Create" / "Done" / "Save" to provision the bot

5. New bot appears in bot list or bot detail screen opens

## Driving it with `computerUse`

Use the `computerUse` subagent to interact with the desktop GUI.

### Step-by-Step Drive

```python
# 0. Prerequisite: App launched, session validated by Doctor
# Screenshot confirms bot list / home screen visible (not login form)

# 1. Take initial screenshot
screenshot_1 = computer_use.screenshot()
# Verify: Bot list or home screen visible
# If login form visible: STOP, report "Session expired"

# 2. Locate and click "Create a Bot" button
# Visual search for button with text "Create" / "New Bot" / "+ Bot"
# Click coordinates or use accessibility selector if available
computer_use.click(x=BUTTON_X, y=BUTTON_Y)
# OR
computer_use.click_text("Create a Bot")

# 3. Wait for bot creation form to appear
time.sleep(1)
screenshot_2 = computer_use.screenshot()
# Verify: Form visible with "Name" field

# 4. Fill bot name
computer_use.type("Verification Bot $(date +%s)")  # Unique name with timestamp
# OR click name field first
computer_use.click_text("Name")
computer_use.type("Test Agent for Packaging Verification")

# 5. Optional: Fill description
computer_use.press("Tab")  # Move to next field
computer_use.type("Created by verification skill to test packaging changes")

# 6. Optional: Select or enter role
# Skip if not required, or click dropdown and select a role

# 7. Click "Create" / "Done" button
screenshot_3 = computer_use.screenshot()
computer_use.click_text("Create")
# OR
computer_use.click_text("Done")

# 8. Wait for bot creation to complete
time.sleep(2)  # May take a moment to provision on cloud

# 9. Verify bot appears in list
screenshot_4 = computer_use.screenshot()
# Check: New bot name visible in bot list
# OR bot detail screen opened for the new bot

# 10. Capture final state
screenshot_5 = computer_use.screenshot()
```

### Evidence Capture

Save screenshots at each step:

```bash
ARTIFACTS_DIR="/opt/cursor/artifacts/grokbot-verify-$(date +%s)"
mkdir -p "$ARTIFACTS_DIR"

# Screenshots from computerUse:
# 01-authenticated-home-screen.png
# 02-click-create-bot-button.png
# 03-bot-creation-form.png
# 04-bot-created-success.png
# 05-new-bot-in-list.png
```

### Success Criteria

✓ Bot creation form appeared after clicking "Create a Bot"  
✓ Form accepted name input  
✓ Create button submitted successfully  
✓ New bot appears in bot list or detail screen  
✓ No error messages or crashes

### Failure Indicators

✗ "Create a Bot" button not found (UI regression)  
✗ Bot creation form doesn't open (click handler broken)  
✗ Form fields not interactable (rendering issue)  
✗ "Create" button does nothing (API call failing silently)  
✗ Error message appears (binary incompatibility, cloud service issue)  
✗ App crashes during bot creation (critical packaging bug)

## Gotchas

1. **Button label variations:** "Create a Bot" vs "New Bot" vs "+ Create Bot". Visual search or fuzzy text matching may be needed.

2. **Form field order:** Name field may not be first. Use Tab navigation or click the specific field.

3. **Async provisioning:** Bot creation may take 1-3 seconds. The UI might show a loading spinner or immediately open the bot detail screen. Wait after clicking "Create" before checking for success.

4. **Empty bot list UX:** If no bots exist yet, "Create a Bot" button may be center-screen with onboarding text. After creating the first bot, the button moves to top-right or sidebar.

5. **Unique names:** If bot names must be unique (unclear from docs), append timestamp or random string to avoid collision with previous test runs.

6. **Session expiry during test:** If the session expires mid-test (unlikely for a fresh session but possible), the app may suddenly show login form. Doctor should catch this pre-flight, but if it happens mid-test, report: "Session expired during test run".

7. **Network dependency:** Bot creation requires network access to Grok Bot cloud service. If offline or service is down, creation will fail. Check for error messages like "Network error" or "Service unavailable".

8. **Subscription check:** If the account's subscription has expired or been downgraded, bot creation may fail with "Subscription required" or similar. This is an account issue, not a packaging bug.

9. **Cleanup:** Created test bots persist in the account. They can be deleted via UI later, or left as harmless artifacts. Verification runs create at most one bot per run (with timestamp in name for uniqueness).

10. **Binary compatibility:** This is the KEY test. If the Linux port's Electron version, system libraries, or binary modifications cause incompatibility with the Grok Bot cloud service API, agent creation is the first place it will break. A successful create proves the client-server protocol still works.

11. **Screenshot OCR for validation:** Since we can't query DOM directly, use OCR or visual pattern matching to confirm bot name appears in the list. The `computerUse` subagent should support text recognition in screenshots.

12. **Modal vs inline form:** Bot creation form may be a modal overlay (center-screen popup) or inline panel (right sidebar). Look for either pattern.
