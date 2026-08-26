---
name: verify-grokbot-linux
description: Drive the Grok Bot Linux desktop app and grokbot-update-manager CLI to prove launch, first-run sign-in UI, updates, and desktop integration. Use when verifying grokbot-linux packaging, the launcher flags, or update-manager behavior.
---

# Verify Grok Bot Linux

This repo packages Cursor's Grok Bot Electron app for Linux. The thing a user opens is the desktop window from `grok-bot-linux`. Next to that is `grokbot-update-manager` (status, diagnose, check-now) and the `sand://` desktop handler.

Local files are isolated. `--user-data-dir` is always `.work/verify-grokbot-linux/profile`, never `~/.config/Grok Bot`. That profile is persistent. Sign in once, then later `launch` reuses the session. `cleanup` kills the verify window and deletes `run-<id>/` logs. It does not delete the profile or `evidence/`. `launch --fresh` or `reset-profile` wipes the profile when you actually want a first-run Sign in screen.

Login is not a fake/dev environment. **Sign in** uses real Cursor auth in the system browser, and a signed-in verify window talks to the same production account as the daily app. Bots, jobs, and Computer view work created there are real. The owner allowed that for verification. Still do not open or click around in the live profile.

Click **Sign in** only when `foreign_pids` is empty. The `sand://` handler is machine-global. If the daily Grok Bot window is open, the OAuth return can land there instead of the verify window. Close that window first, then complete login in the isolated instance.

Logged-in chat and Computer view are not in the feature map yet. They can use this isolated signed-in profile later. They must not use `~/.config/Grok Bot`.

Python needs `websocket-client` (`import websocket`). Fedora does not ship it as an RPM here; it must already be on `PYTHONPATH`.

The installed payload can be newer than this checkout. `VERSION` / `BUILD_ID` in the repo are pins for a build, not a doctor failure. Doctor reads `/usr/share/grok-bot-linux` and the RPM.

## Launch

Put the helper on `PATH` or call it by repo path.

```bash
CTRL="$PWD/.cursor/skills/verify-grokbot-linux/helpers/control-grokbot"
"$CTRL" launch
"$CTRL" doctor --json
```

Ready means CDP on `127.0.0.1:<port>` returns a User-Agent containing `GrokBot/`, a page target exists (the version endpoint can answer first), and the window title is `Grok Bot` with visible UI. That UI is Sign in on an empty or `--fresh` profile, or the signed-in app after the owner has logged in once. The helper writes run logs under `.work/verify-grokbot-linux/run-<id>/` and points `.work/verify-grokbot-linux/CURRENT` at that id. Chromium state is always `$PWD/.work/verify-grokbot-linux/profile`.

`launch` fails if a previous verification pid is still alive. It never passes the live profile path. `launch --fresh` deletes the verify profile first (app must already be stopped).

Teardown is `cleanup` (see Cleanup). There is no long-lived server besides the Electron process this run started.

GPU stays on, same as a user launch. Set `GROKBOT_DISABLE_GPU=1` only if the compositor cannot attach.

## Doctor

```bash
"$CTRL" doctor --json
```

Worth driving only when `ok` is true. That requires:

- main pid alive
- CDP answering with `GrokBot/` in User-Agent
- `--user-data-dir` is `.work/verify-grokbot-linux/profile`, not `~/.config/Grok Bot`
- argv contains `--no-sandbox` and `--renderer-process-limit=3`
- `"uses_persistent_profile": true`

`foreign_pids` lists other `grok-bot.bin` main processes, including the live window and its `local-exec-daemon`. Non-empty is normal if the user already has the app open. It does not fail doctor. It does block `browser click --name "Sign in"`.

If anything looks off, run doctor before another click.

## Drive

Browser actions go through CDP on the isolated instance:

```bash
"$CTRL" browser info
"$CTRL" background
"$CTRL" presence
"$CTRL" browser wait-text --text "Sign in"
"$CTRL" browser wait-ready
"$CTRL" browser snapshot --aria --path FILE
"$CTRL" browser screenshot --path FILE
"$CTRL" browser click --role button --name "Sign in"
"$CTRL" cmdline
```

Stable handles from a first-run isolated window:

- document title `Grok Bot`
- `main` named `Grok Bot`
- heading `Grok Bot`
- button `Sign in`
- window buttons `Minimize window`, `Maximize window`, `Close window`
- onboarding root `data-platform="linux"` and `data-step="landing"`
- URL `file:///usr/share/grok-bot-linux/resources/app.asar/dist/renderer/index.html`

Prefer those names over CSS class hashes (`sand-ixxii4` and friends change).

Update CLI goes through isolated XDG dirs, never `~/.local/state/grokbot-update-manager`:

```bash
"$CTRL" cli -- grokbot-update-manager status --json
"$CTRL" cli -- grokbot-update-manager diagnose --json
```

The helper allows `check-now`. It refuses `install-ready`, `rollback`, `daemon`, and the privileged `install-*` commands. Those install RPMs or race the live updater.

Read the feature file before proving a path. A proof that uses one entry point is incomplete when the map lists others.

## Evidence

Write proof under `.work/verify-grokbot-linux/evidence/<feature>/`. That directory survives `cleanup`. `.work/` is gitignored.

```bash
EV="$("$CTRL" evidence-dir)"
mkdir -p "$EV/launch"
```

Standards:

- Drive the real window or the real `grokbot-update-manager` binary. Do not stub Electron or call internal Python helpers as a substitute for the CLI.
- Capture the action and the resulting state. A screenshot of the landing screen is not enough without argv (launcher flags) or a second read (ARIA snapshot, JSON).
- Side effects: isolated `user-data` must be the verify path; updater JSON `diagnose.state_dir` must be under the verify root.
- Completing Sign in is allowed only in the isolated profile, and only after `foreign_pids` is empty. That login is production Cursor auth. Do not install packages.

Minimum launch proof: ARIA snapshot, screenshot of the actual UI (Sign in or signed-in home), doctor JSON, and cmdline showing `--no-sandbox` plus `--user-data-dir=` ending in `/profile`.

## Cleanup

```bash
"$CTRL" cleanup
```

That kills the PIDs recorded for this run, then deletes `run-<id>/`. It does not delete `evidence/` or `.work/verify-grokbot-linux/profile`. It does not kill by process name. It does not touch the live profile.

If a drive fails, run `cleanup` before the next `launch` so ports and the CURRENT file are not leftover.

`stop` kills processes and keeps the run directory for logs.

`reset-profile` deletes the persistent verify profile. Use it only when you mean to throw away the signed-in session.

## Helpers

`helpers/control-grokbot` is executable. `helpers/cdp.py` is the CDP client it calls. Invocation is the commands above. Do not reverse-engineer CDP by hand unless the helper is broken.
