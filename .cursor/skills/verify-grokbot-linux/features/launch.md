# Launch window

Launch window is the first thing a user gets from `grok-bot-linux`: a Grok Bot window on Linux with this port's RAM flags. A new or `--fresh` profile shows the unauthenticated landing page. A profile that already signed in opens the signed-in app.

## Sub-features

- `launch-start` starts a window from the PATH wrapper.
- `launch-identity` shows title `Grok Bot`.
- `launch-flags` keeps `--no-sandbox` and `--renderer-process-limit=3` on the main process.
- `launch-isolate` uses `.work/verify-grokbot-linux/profile`, not the live profile, and keeps that directory across `cleanup`.
- `launch-fresh` with `launch --fresh` wipes the verify profile and shows Sign in again.

## How to get to it (user POV)

- Run `grok-bot-linux` in a terminal.
- Choose **Grok Bot Linux** in the application menu.
- Follow the desktop file Exec line `/usr/share/grok-bot-linux/grok-bot-linux %U`.

## Driving it with control-grokbot

Preconditions:

- `grok-bot-linux` is on PATH.
- No verification run is already recorded as alive.
- `control-grokbot doctor` is not required before `launch`; it is required before treating the window as ours.

- **Start isolated instance.** Run `control-grokbot launch`. Stdout contains `launched run=` plus a pid, port, and `user-data=` ending in `/profile`. The process stays up.
- **Health.** Run `control-grokbot doctor --json`. JSON has `"ok": true`, `"uses_live_profile": false`, `"uses_persistent_profile": true`, and `"user_agent"` containing `GrokBot/`.
- **Identity.** Run `control-grokbot browser info`. JSON `title` is `Grok Bot`. `platform` is `linux` when still on landing.
- **First-run landing.** Only after `control-grokbot launch --fresh` (or a never-signed-in profile). Info `step` is `landing` and `text` contains `Sign in` and `Your team of always-on Bots that you can give real work to.` Snapshot has `heading	Grok Bot` and `button	Sign in`.
- **Flags.** Run `control-grokbot cmdline`. The argv contains `--no-sandbox`, `--renderer-process-limit=3`, `--js-flags=--optimize-for-size --max-old-space-size=384 --max-semi-space-size=4`, and `--user-data-dir=` pointing at `.work/verify-grokbot-linux/profile`.
- **Proof.** Save doctor JSON, cmdline, an ARIA snapshot, and a screenshot under `$EV/launch/`. After `control-grokbot cleanup`, those files still exist and `.work/verify-grokbot-linux/profile` still exists.

Menu launch is the same binary as the PATH wrapper. If `launch` already proved the wrapper, still confirm the desktop `Exec=` line in [desktop-integration](./desktop-integration.md). Do not call that a window launch.

## Gotchas

- Repo `VERSION` can lag the installed RPM. Doctor uses `/usr/share/grok-bot-linux/VERSION` and `rpm -q grokbot-linux`.
- Two instances can run if user-data dirs differ. Doctor `foreign_pids` is expected when the user already has the app open.
- `--js-flags` must stay one switch with spaces. A comma-joined value is a launcher bug; Chromium then ignores the V8 limits.
- Do not pass `--single-process` or `--renderer-process-limit=1`. Those break Computer view even if landing still paints.
- `chrome_crashpad_handler` spawning is normal. The reporter flags keep it from staying as a useful service; deleting the binary prevents GPU/renderer start.
- Do not run `launch --fresh` or `reset-profile` if you mean to keep the signed-in verify session.
- `cleanup` is not a logout. The next `launch` reopens the same profile.
