# Grok Bot Linux port

Unofficial Linux port of Cursor's Grok Bot desktop agent. This project is not affiliated with Cursor or xAI.

## Install

On Fedora/RHEL (dnf), Debian/Ubuntu (apt), or Arch (pacman), clone this repository and build the native package on this computer:

```bash
git clone https://github.com/androso/grokbot-linux.git
cd grokbot-linux
make bootstrap-native
```

`make bootstrap-native` installs build tools, downloads Cursor's linux-x64 `.deb`, builds the slimmed tarball, wraps it in the host format, and installs it:

- Fedora, RHEL, Alma, Rocky, Nobara: RPM via `dnf`
- Debian, Ubuntu, Mint, Pop!_OS, Zorin, MX, elementary: `.deb` via `apt`
- Arch, CachyOS, EndeavourOS, Manjaro: `pkg.tar.zst` via `pacman`

If the tools are already present, use `make install-native`. Installing the same version again reinstalls the payload so a local rebuild actually lands.

That puts the app in `/usr/share/grok-bot-linux`, wrappers on `PATH` (`grok-bot-linux`, `sand`), a desktop entry, the `sand://` handler, and `grokbot-update-manager`. Launch from the menu or `grok-bot-linux`.

Atomic/ostree hosts (Silverblue, Kinoite, Bazzite) cannot use the native installer. Build in toolbox or distrobox.

## Uninstall

Close Grok Bot Linux, then remove the native package:

```bash
# Fedora / RHEL
sudo dnf remove grokbot-linux

# Debian / Ubuntu
sudo apt remove grokbot-linux

# Arch
sudo pacman -R grokbot-linux
```

Package removal stops the user update service. If an old service remains:

```bash
systemctl --user disable --now grokbot-update-manager.service
systemctl --user daemon-reload
```



## Updates

Native packages include `grokbot-update-manager` unless you build with `PACKAGE_WITH_UPDATER=0`. Enable the user service on this computer:

```bash
systemctl --user enable --now grokbot-update-manager.service
systemctl --user status grokbot-update-manager.service
journalctl --user -u grokbot-update-manager.service
```

That daemon checks Cursor feeds, rebuilds the native package locally from the linux-x64 `.deb`, waits for the app to exit, then installs it (`dnf`, `apt`, or `pacman`). The previous cached package remains available for rollback. Polkit/pkexec prompts for the privileged install.

```bash
grokbot-update-manager status
grokbot-update-manager status --json
grokbot-update-manager check-now
grokbot-update-manager diagnose
grokbot-update-manager install-ready
grokbot-update-manager rollback
```

From a trusted checkout:

```bash
make update-native
```

To build a manual-update package (no local daemon):

```bash
PACKAGE_WITH_UPDATER=0 make package
make install
```

Optional `~/.config/grokbot-update-manager/config`:

```text
poll_seconds=21600
auto_install_on_app_exit=true
```



## How the RAM flags work

`scripts/launcher.sh` is copied into the tarball as `grok-bot-linux`. Upstream's binary is renamed to `grok-bot.bin`. The wrapper always passes:

- `--no-sandbox` — required for Computer view. Upstream Electron crash-loops a sandboxed `<webview>` with `FATAL:platform_shared_memory_region_posix.cc`. The official Cursor `.deb` has the same bug on Ubuntu. The flag weakens Chromium process isolation; it is required for Computer view, not optional.
- `--renderer-process-limit=3` — browser + UI renderer + Computer `<webview>`; no spare renderers
- `--js-flags="--optimize-for-size --max-old-space-size=384 --max-semi-space-size=4"` — V8 in Electron 42 rejects a comma-joined value as one unknown flag, so this is one switch with spaces
- Chromium crash reporter, extensions, sync, and related browser background services off. Those are Chrome-the-browser features Grok Bot does not use; leaving them on wastes RAM. The `chrome_crashpad_handler` binary still has to stay in the tree: Electron posix_spawns it during init even with the reporter disabled, and a stub or a missing file blocks GPU and renderer startup. The flags keep the handler from staying resident.
- `--disk-cache-size=10485760`

It does **not** pass `--single-process` or `--renderer-process-limit=1` (those break Computer view). GPU stays on unless `GROKBOT_DISABLE_GPU=1`.

Wayland sessions (`WAYLAND_DISPLAY` set) also get `--ozone-platform-hint=auto --enable-features=WaylandWindowDecorations`.

## Build from the `.deb`

```bash
bash scripts/detect-version.sh
bash scripts/port.sh 0.24.0 302d75da596fc8d11ee0446a19b31c33c6676c2c
make package
```

`scripts/port.sh` with no args calls `detect-version.sh` first and uses that `deb_url`. Output is `dist/Grok_Bot_<ver>_linux_x64.tar.gz`. `make package` wraps that tarball in the host format: `scripts/rpm.sh` (Fedora/RHEL), `scripts/deb.sh` (Debian/Ubuntu), or `scripts/pkg.sh` (Arch). `make bootstrap-native` runs the same path and then installs the newest package.

Version discovery reads the darwin/win32 Cursor update API (the Linux feed is empty), takes the 40-hex `buildId` from the download URL, and HEADs the reconstructed linux-x64 `.deb`. If that HEAD is not 200, the build fails. This pass does not fuse a Windows `.exe` or a macOS `.dmg`.

## License

The packaging scripts, launcher, updater, systemd unit, polkit policy, Makefile, tests, and documentation in this repository are MIT. See `LICENSE`.

Grok Bot, Electron, and the files extracted from Cursor's `.deb` are proprietary Cursor / xAI software. This project does not grant rights to that payload. Use of Grok Bot remains subject to Cursor / xAI terms.

## Disclaimer

Provided as-is, with no warranty. Cursor or xAI may change feeds, binaries, or terms at any time. Do not present this as an official Cursor, xAI, or Grok product.