# grokbot-linux Feature Map

This directory contains verification recipes for user-facing features of the **Grok Bot desktop application** - the AI agent product this repo packages for Linux.

## Feature Index (Behind-Login App Features)

### Primary Features (Product Verification)

1. **[Create an Agent](./create-agent.md)** ⭐ - Create a new Bot (AI teammate) in the Grok Bot app
2. **[View Bot List](./view-bot-list.md)** - Display all Bots on your account's shared computer
3. **[Message a Bot](./message-bot.md)** - Send a task or question to a Bot via chat thread
4. **[Bot Settings](./bot-settings.md)** - View and configure Bot details, role, and permissions
5. **[Account Settings](./account-settings.md)** - Access user profile, subscription info, and preferences

### Secondary Features (Packaging/Update Manager)

6. **[Update Manager Status](./update-manager-status.md)** - CLI tool for checking installed version and updates
7. **[Update Manager Diagnostics](./update-manager-diagnostics.md)** - System checks for the update daemon

## Testing Strategy

### Authentication Bypass

All **primary features** require bypassing the Cursor/Grok login screen. This is accomplished by:

1. **One-time human login** (requires paid Cursor Ultra / SuperGrok Heavy / Cursor Teams Premium subscription)
2. **Back up the session profile** (typically `~/.config/sand/`)
3. **Reuse the session** for all verification runs

The Doctor check confirms the app opens to the authenticated home screen (bot list visible) instead of the login form.

### Primary vs Secondary

- **Primary features** test the desktop app GUI and require authentication
- **Secondary features** test the CLI update manager and work without auth (isolated test directories)

### What's Blocked Without a Paid Account

If no seeded session exists and no one on the team has a paid Grok Bot subscription:
- Mark **all primary features** as **BLOCKED - requires paid subscription for session seed**
- Still ship the skill with complete documentation
- Features can be verified on any machine with a seeded session backup

## Feature Document Structure

Each feature has four H2 sections:

1. **Sub-features** - Breakdown of what the feature does
2. **How to get to it (user POV)** - Navigation from authenticated home screen (AFTER login bypass)
3. **Driving it with `computerUse`** - GUI automation steps with screenshots
4. **Gotchas** - Edge cases, timeouts, known issues

Entry paths start from the **authenticated home screen**, not from the login form.

## Priority Feature: Create an Agent

Per the task requirements, **Create an Agent** is the regression example specifically called out. If packaging changes break agent creation, this skill must catch it.

Minimum viable proof:
1. App launches with seeded session
2. Doctor confirms authenticated (bot list visible, not login form)
3. Drive "Create an Agent" feature
4. Capture evidence: new bot appears in list
5. Cleanup: evidence preserved, app optionally stopped
