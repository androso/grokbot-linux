# Account Settings

Access user profile, subscription info, and app preferences. Validates account integration and settings UI.

## Sub-features

- View logged-in user email/name
- See subscription tier (Cursor Ultra, SuperGrok Heavy, etc.)
- Access app preferences (notifications, theme, etc.)
- View usage or billing info (if available)
- Sign out option

## How to get to it (user POV)

**Prerequisites:** Already logged in

From any app screen:

1. Look for profile icon or menu (usually top-right)
2. Click profile icon or hamburger menu
3. Select "Settings" or "Account" or "Preferences"
4. OR click username/email in UI

## Driving it with `computerUse`

```python
# 1. From any authenticated screen
screenshot_1 = computer_use.screenshot()

# 2. Click profile/settings menu (top-right corner)
# Look for icon, username, or "Settings" text
computer_use.click(x=TOP_RIGHT_X, y=TOP_RIGHT_Y)

# 3. Click "Settings" or "Account" in dropdown
computer_use.click_text("Settings")

# 4. Wait for settings screen
time.sleep(1)
screenshot_2 = computer_use.screenshot()
# Verify: User email visible, subscription info, app preferences

# 5. Capture evidence
```

## Evidence

- Screenshot showing user email/name (proves logged in)
- Subscription tier visible
- Settings options present

## Gotchas

1. **Profile menu location:** May be top-right icon, hamburger menu, or bottom navigation.

2. **Redacted PII:** When capturing evidence, be mindful of user email/name in screenshots. These are account-specific.

3. **Sign out danger:** Do NOT click "Sign Out" during verification - it will invalidate the seeded session!
