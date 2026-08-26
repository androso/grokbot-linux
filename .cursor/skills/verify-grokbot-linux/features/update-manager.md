# Update manager

Update manager is the local updater the user runs as `grokbot-update-manager` or via the desktop action **Check for updates**. It reports installed version, talks to Cursor feeds, and can build a native package. Verification must not install that package.

## Sub-features

- `updater-status` prints persisted candidate and installed facts.
- `updater-diagnose` adds builder path, app liveness, and isolated directories.
- `updater-check-idle` runs `check-now` against Cursor feeds without installing.

## How to get to it (user POV)

- Run `grokbot-update-manager status` or `status --json`.
- Run `grokbot-update-manager diagnose` or `diagnose --json`.
- Run `grokbot-update-manager check-now`.
- Choose **Check for updates** on the Grok Bot Linux desktop entry.
- Enable the user unit `grokbot-update-manager.service` (daemon). Do not start a second daemon from verification.

## Driving it with control-grokbot

Preconditions:

- `/usr/bin/grokbot-update-manager` exists.
- Commands run only through `control-grokbot cli` so `GROKBOT_STATE_DIR` / `CACHE_DIR` / `CONFIG_DIR` are under `.work/verify-grokbot-linux/`.
- Do not run `install-ready`, `rollback`, `daemon`, or privileged `install-*`.

- **Status JSON.** Run `control-grokbot cli -- grokbot-update-manager status --json`. Exit code `0`. JSON has `installed_version` equal to `rpm -q --qf '%{VERSION}\n' grokbot-linux` (on Fedora) and `installed_build_id` equal to the contents of `/usr/share/grok-bot-linux/BUILD_ID`.
- **Diagnose JSON.** Run `control-grokbot cli -- grokbot-update-manager diagnose --json`. `diagnose.app_bin` is `/usr/share/grok-bot-linux/grok-bot.bin`. `diagnose.builder_root` is `/usr/share/grok-bot-linux/update-builder`. `diagnose.source` is `feed`. `diagnose.state_dir` and `diagnose.cache_dir` are under `.work/verify-grokbot-linux/`. `diagnose.app_running` is true if any `grok-bot.bin` is running, including the live window.
- **Feed check.** Run `control-grokbot cli -- grokbot-update-manager check-now`. Exit code `0`. If the feed matches the installed build, stderr contains `no update` and status JSON `status` is `idle`. If the feed is newer, the command may download the upstream `.deb` and build a package into the isolated cache. It must not run `dnf`/`apt`/`pacman` install. `~/.local/state/grokbot-update-manager/state.json` mtime must not change.
- **Proof.** Save the JSON bodies to `$EV/update-manager/status.json` and `$EV/update-manager/diagnose.json`. For `check-now`, save stdout/stderr and a second `status --json`.

The desktop action **Check for updates** is the same `check-now` binary. Confirm the desktop `Exec=` line in [desktop-integration](./desktop-integration.md). Do not fire that action from the menu during a live user session.

## Gotchas

- Isolated `status` starts at `idle` with empty `last_check_at`. That is not the live updater's state. Do not compare it to `~/.local/state/grokbot-update-manager/state.json` except to prove isolation.
- `check-now` takes a lock. Using the live state dir races the user service. Always isolate.
- `app_running` is true for the live window even when the isolated Electron instance is stopped. That is the updater's job (wait until Grok Bot exits before installing).
- `check-now` on a new feed version is slow and large. Prefer the idle path when installed already matches the feed.
- `install-ready` and `rollback` need the app closed and will replace the RPM. Out of scope.
