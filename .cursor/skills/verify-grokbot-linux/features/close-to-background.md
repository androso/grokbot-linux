# Close to background

The titlebar Close button, Alt+F4, and the window manager close control hide Grok Bot instead of quitting. The process stays running so notifications can still fire. File → Quit and Ctrl+Q exit the process. Launching the app again while it is hidden brings the window back.

## Sub-features

- `close-hides` turns the Close window button into a hide: the process stays up and the document is not visible.
- `relaunch-shows` brings a hidden window back when `grok-bot-linux` is started again.
- `quit-exits` still kills the process from File → Quit or Ctrl+Q.
- `presence-json` reports alive, CDP, `document.visibilityState`, and a mapped WM window when a checker exists.

## How to get to it (user POV)

- Click the titlebar **Close window** button (ARIA name `Close window`).
- Press Alt+F4 or use the window manager close control on the Grok Bot window.
- Run `grok-bot-linux` again, or choose **Grok Bot Linux** in the application menu, while the app is hidden.
- Choose **Quit** in the File menu, or press Ctrl+Q, when you mean to exit.

## Driving it with control-grokbot

Preconditions:

- `control-grokbot launch` has produced a doctor JSON with `"ok": true`.
- Prefer `foreign_pids` empty so WM inspection is not looking at the daily window.
- `wmctrl` or gdbus window listing is optional. Missing checkers must not fail `presence`.

- **Hide.** Run `control-grokbot background`. That clicks the button named `Close window`. Then `control-grokbot presence` JSON has `"alive": true`, `"cdp": true`, and `"visibilityState": "hidden"`. If a WM checker is present, `"wm_window"` is `false`.
- **Show.** Run `grok-bot-linux` (PATH wrapper) while that process is still alive. `control-grokbot presence` JSON has `"visibilityState": "visible"`. If a WM checker is present, `"wm_window"` is `true`.
- **Quit.** In the Grok Bot window, File → Quit or Ctrl+Q. `control-grokbot presence` JSON has `"alive": false`. CDP is down. The updater may install after that.
- **Proof.** Save `presence` JSON after hide, after show, and after quit under `$EV/close-to-background/`. Include an ARIA snapshot taken before hide that still lists `button	Close window`.

Menu relaunch is the same binary as the PATH wrapper. Confirm the desktop `Exec=` line in [desktop-integration](./desktop-integration.md). Do not add a desktop Quit action; it cannot quit without a new protocol.

## Gotchas

- Close is not Quit. After Close the process is still `grok-bot.bin`, so `make install` and `grokbot-update-manager install-ready` keep waiting.
- A live Grok Bot window in `~/.config/Grok Bot` also matches a WM title of Grok Bot. Empty `foreign_pids` before treating `"wm_window"` as the verify window.
- `presence` does not fail when `wmctrl` and gdbus window listing are missing. Process, CDP, and `visibilityState` are still the proof.
- Ctrl+Q and File → Quit go through `before-quit`. Killing the pid with `control-grokbot stop` also ends the process, but that is not the user Quit path.
