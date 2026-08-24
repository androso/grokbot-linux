# Grok Bot Linux port

Unofficial Linux port of Cursor's Grok Bot desktop agent. This project is not affiliated with Cursor or xAI.

This repository is **packaging and a launcher**, not the Grok Bot application. Grok Bot remains proprietary Cursor / xAI software. Builds download Cursor's unpublished linux-x64 `.deb` and wrap it as a Fedora RPM plus a slimmed tarball. GitHub Releases redistribute that payload.

The tarball keeps upstream Linux Electron and native modules. The launcher injects RAM flags and `--no-sandbox`. Computer view needs `--no-sandbox` because of an upstream `<webview>` shared-memory crash (`FATAL:platform_shared_memory_region_posix.cc`). The official `.deb` has the same bug on Ubuntu. `--no-sandbox` weakens Chromium process isolation; it is required for Computer view, not optional.

Agent desktop notifications use libnotify. The launcher keeps the UI renderer awake and sets `CHROME_DESKTOP` so Plasma/GNOME can match `grok-bot.desktop`. The RPM also ships a hidden `sand.desktop` alias (the Electron package name is `sand`) and marks both files with `X-GNOME-UsesNotifications=true`. Restart Grok Bot after install. Toasts fire when the window is not focused and the agent has notify-on-updates enabled.

## Install

On Fedora, clone this repository and install the native RPM:

```bash
git clone https://github.com/androso/grokbot-linux.git
cd grokbot-linux
make bootstrap-native
```

`make bootstrap-native` installs build tools, builds the slimmed tarball, wraps it in an RPM, and runs `dnf install`. If the tools are already present, use `make install-native`. `dnf install` is a no-op when the same NEVRA is already installed; `make install` then uses `dnf reinstall` so a rebuilt payload actually lands.

That puts the app in `/usr/share/grok-bot`, wrappers on `PATH` (`grok-bot`, `sand`, `grokbot`), a desktop entry, the `sand://` handler, and `grokbot-update-manager`. Launch from the menu or `grok-bot`.

Tarball-only (any distro):

```bash
tar -xzf Grok_Bot_*_linux_x64.tar.gz
cd Grok_Bot_*_linux_x64
./grok-bot
```

Optional: set `GROKBOT_DISABLE_GPU=1` to turn the GPU off. That path often uses SwiftShader and can raise RSS, so it is off by default.

`sand://` login links work through the shipped `grok-bot.desktop` `MimeType` (`x-scheme-handler/sand`). The RPM registers that handler. For a tarball unpack, install the desktop file if you want the handler:

```bash
install -Dm644 grok-bot.desktop ~/.local/share/applications/grok-bot.desktop
install -Dm644 grok-bot.png ~/.local/share/icons/hicolor/256x256/apps/grok-bot.png
sed -i "s|^Exec=grok-bot|Exec=$(pwd)/grok-bot|" ~/.local/share/applications/grok-bot.desktop
update-desktop-database ~/.local/share/applications
```

## Uninstall

Close Grok Bot, then remove the RPM:

```bash
sudo dnf remove grokbot-linux
```

Package removal stops the user update service. If an old service remains:

```bash
systemctl --user disable --now grokbot-update-manager.service
systemctl --user daemon-reload
```

## Updates

Native RPMs include `grokbot-update-manager` unless you build with `PACKAGE_WITH_UPDATER=0`. The user service checks Cursor feeds, rebuilds this RPM, and waits for the app to exit before `dnf install`. The previous cached RPM remains available for rollback.

```bash
grokbot-update-manager status
grokbot-update-manager status --json
grokbot-update-manager check-now
grokbot-update-manager diagnose
grokbot-update-manager install-ready
grokbot-update-manager rollback
```

```bash
systemctl --user enable --now grokbot-update-manager.service
systemctl --user status grokbot-update-manager.service
journalctl --user -u grokbot-update-manager.service
```

From a trusted checkout:

```bash
make update-native
```

To build a manual-update package:

```bash
PACKAGE_WITH_UPDATER=0 make rpm
make install
```

Optional GitHub-release installs instead of a local rebuild:

```text
# ~/.config/grokbot-update-manager/config
source=github
github_repo=androso/grokbot-linux
```

## How the RAM flags work

`scripts/launcher.sh` is copied into the tarball as `grok-bot`. Upstream's binary is renamed to `grok-bot.bin`. The wrapper always passes:

- `--no-sandbox` — required for Computer view (see above)
- `--renderer-process-limit=3` — browser + UI renderer + Computer `<webview>`; no spare renderers
- `--js-flags="--optimize-for-size --max-old-space-size=384 --max-semi-space-size=4"` — V8 in Electron 42 rejects a comma-joined value as one unknown flag, so this is one switch with spaces
- crash reporter, extensions, sync, and related Chromium background services off. The `chrome_crashpad_handler` binary stays in the tree: Electron still spawns it at init, and a stub or a missing file blocks GPU and renderer startup
- `--disk-cache-size=10485760`

It does **not** pass `--single-process` or `--renderer-process-limit=1` (those break Computer view). GPU stays on unless `GROKBOT_DISABLE_GPU=1`.

Wayland sessions (`WAYLAND_DISPLAY` set) also get `--ozone-platform-hint=auto --enable-features=WaylandWindowDecorations`.

## Build from the `.deb`

```bash
bash scripts/detect-version.sh
bash scripts/port.sh 0.24.0 302d75da596fc8d11ee0446a19b31c33c6676c2c
bash scripts/rpm.sh
```

`scripts/port.sh` with no args calls `detect-version.sh` first and uses that `deb_url`. Output is `dist/Grok_Bot_<ver>_linux_x64.tar.gz`. `scripts/rpm.sh` wraps that tarball in a Fedora RPM (`packaging/grokbot-linux.spec`). `make bootstrap-native` runs the same path and then installs the newest RPM.

Version discovery reads the darwin/win32 Cursor update API (the Linux feed is empty), takes the 40-hex `buildId` from the download URL, and HEADs the reconstructed linux-x64 `.deb`. If that HEAD is not 200, the build fails. This pass does not fuse a Windows `.exe` or a macOS `.dmg`.

The first GitHub Release of a version that already matches `VERSION` is a `workflow_dispatch` with that version (rebuild). A same-version SHA change in `BUILD_ID` also counts as new. Releases attach the tarball and the Fedora RPM.

## License

The packaging scripts, launcher, updater, systemd unit, polkit policy, Makefile, tests, and documentation in this repository are MIT. See `LICENSE`.

Grok Bot, Electron, and the files extracted from Cursor's `.deb` are proprietary Cursor / xAI software. This project does not grant rights to that payload. Use of Grok Bot remains subject to Cursor / xAI terms.

## Disclaimer

Provided as-is, with no warranty. Cursor or xAI may change feeds, binaries, or terms at any time. Do not present this as an official Cursor, xAI, or Grok product.
