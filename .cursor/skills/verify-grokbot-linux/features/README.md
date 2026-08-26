# Grok Bot Linux verification map

This directory is the maintained source for verifying user-facing behavior of the grokbot-linux port. Read the index before driving the app, then use the matching feature file as the recipe.

## Baseline preconditions

- The native package is installed (`grok-bot-linux` on PATH, payload under `/usr/share/grok-bot-linux`).
- Launch through `control-grokbot launch` so the profile is `.work/verify-grokbot-linux/profile`.
- Never pass `--user-data-dir` pointing at `~/.config/Grok Bot`.
- Run `control-grokbot doctor --json` and require `"ok": true` before clicks.
- A live Grok Bot window may already be open. Leave it alone. Do not click **Sign in** while `foreign_pids` is non-empty. After that window is closed, the owner's Cursor account may sign in to the isolated profile. Later launches reuse that session. `launch --fresh` wipes it.
- Put `control-grokbot` on PATH or call `.cursor/skills/verify-grokbot-linux/helpers/control-grokbot`.
- Python must import `websocket`.

## Driving conventions

- Start every recipe from `control-grokbot launch` unless the feature says it is CLI-only. That reuses the persistent profile. Use `launch --fresh` only when the recipe needs an empty first-run.
- Prefer accessible names (`Sign in`, `Grok Bot`) over hashed `sand-*` classes.
- Treat every command as literal.
- Browser actions go through `control-grokbot browser`.
- Update CLI actions go through `control-grokbot cli -- grokbot-update-manager ...`.
- Restore nothing in the live profile. `run-<id>/` logs are disposable. Keep `.work/verify-grokbot-linux/profile` and evidence.

## Proof and skip reporting

- Capture the user action and the resulting state, not only the final screen.
- UI proof includes an ARIA snapshot and a screenshot with the Grok Bot heading visible.
- CLI proof includes the command, stdout, stderr, and exit code.
- Record the feature ID and entry point with every artifact.
- Report an unreachable path with the attempted command and the unmet precondition.
- Do not report a skipped entry point as verified through a different path.

## Feature entry contract

Each feature file starts with an H1 title and one paragraph describing the user-visible behavior. It then uses exactly four H2 sections in this order.

1. `Sub-features` lists short IDs with one line for each behavior.
2. `How to get to it (user POV)` lists every user entry point.
3. `Driving it with control-grokbot` starts with `Preconditions:` and uses labeled bullets that pair each user action with an exact command and observable result.
4. `Gotchas` lists traps that can waste or invalidate a verification run.

Keep implementation details out of the map. Name only user paths, stable handles, required state, commands, and observable proof.

## Features

- [Launch window](./launch.md) covers isolated startup, persistent profile, first-run landing, and launcher flags.
- [Sign in](./sign-in.md) covers the landing button, browser handoff, and completing login into the persistent verify profile.
- [Update manager](./update-manager.md) covers status, diagnose, and a feed check that must not install.
- [Desktop integration](./desktop-integration.md) covers the menu entry, `sand://` handler, and PATH wrappers.
- [Close to background](./close-to-background.md) covers titlebar Close hiding the window, relaunch showing it, and File → Quit / Ctrl+Q exiting.
