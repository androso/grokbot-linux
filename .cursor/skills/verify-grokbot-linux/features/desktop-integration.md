# Desktop integration

Desktop integration is how the port shows up on Linux: the menu name, icon, PATH wrappers, `sand://` handler, and the hidden `sand.desktop` alias used for notifications.

## Sub-features

- `desktop-menu` installs `grok-bot-linux.desktop` named Grok Bot Linux with `StartupWMClass=grok-bot`.
- `desktop-mime` registers `x-scheme-handler/sand` and `x-scheme-handler/grokbot`.
- `desktop-wrappers` puts `grok-bot-linux` and `sand` on PATH, both ending at the same launcher.
- `desktop-notify` sets `X-GNOME-UsesNotifications=true` on both desktop files.
- `desktop-updates-action` adds **Check for updates** when the package was built with the updater.

## How to get to it (user POV)

- Open the application menu and look for **Grok Bot Linux**.
- Run `grok-bot-linux` or `sand` in a terminal.
- Open a `sand://` URL (OAuth return, protocol handler).
- Right-click the menu entry and choose **Check for updates** if the action exists.

## Driving it with control-grokbot

Preconditions:

- Package is installed. This feature is CLI-only; do not launch Electron unless also proving [launch](./launch.md).
- Read installed files under `/usr/share/applications` and `/usr/bin`, not the repo spec, unless you are proving a rebuild.

- **Desktop file.** Run `desktop-file-validate /usr/share/applications/grok-bot-linux.desktop`. Exit code `0`. File contains `Name=Grok Bot Linux`, `Exec=/usr/share/grok-bot-linux/grok-bot-linux %U`, `StartupWMClass=grok-bot`, `MimeType=x-scheme-handler/sand;x-scheme-handler/grokbot;`, and `X-GNOME-UsesNotifications=true`.
- **Alias.** `/usr/share/applications/sand.desktop` exists, `NoDisplay=true`, same Exec, same notifications key, and validates.
- **Default handler.** Run `xdg-mime query default x-scheme-handler/sand`. Output is `grok-bot-linux.desktop`. Same for `x-scheme-handler/grokbot`.
- **Wrappers.** `command -v grok-bot-linux` and `command -v sand` succeed. `readlink -f "$(command -v grok-bot-linux)"` and `readlink -f "$(command -v sand)"` are the same path (`/usr/share/grok-bot-linux/grok-bot-linux`). `/usr/share/grok-bot-linux/sand` is a symlink to `grok-bot-linux`.
- **Updates action.** If `grep -q 'CheckForUpdates' /usr/share/applications/grok-bot-linux.desktop`, the action Exec is `/usr/bin/grokbot-update-manager check-now`. Do not invoke it from the menu.
- **Proof.** Save the two desktop files, `xdg-mime` output, and `readlink` results under `$EV/desktop-integration/`.

## Gotchas

- `sand.desktop` is hidden on purpose. Notification daemons resolve `CHROME_DESKTOP` / `BAMF_DESKTOP_FILE_HINT` to `grok-bot-linux.desktop`; the alias covers the upstream package name `sand`.
- Opening a real `sand://` URL while the live app is running focuses that app. Do not fire protocol URLs during verification if `foreign_pids` is non-empty.
- `desktop-file-install` may add `X-Desktop-File-Install-Version`. Ignore that key.
- Atomic/ostree hosts cannot use the native installer. If the desktop files are missing, this feature is unreachable and bootstrap was not done on this computer.
