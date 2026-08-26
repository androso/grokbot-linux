# grokbot-linux.spec — Fedora/RHEL package of the low-RAM linux-x64 Grok Bot tarball.
#
# Payload is dist/Grok_Bot_<ver>_linux_x64.tar.gz from scripts/port.sh.
# Build with scripts/rpm.sh so _topdir stays inside the repo.

%{!?grok_ver: %global grok_ver 0.24.0}
%{!?package_with_updater: %global package_with_updater 1}

Name:           grokbot-linux
Version:        %{grok_ver}
Release:        4%{?dist}
Summary:        Grok Bot desktop agent (unofficial Linux port)

License:        Proprietary
URL:            https://github.com/androso/grokbot-linux
Source0:        Grok_Bot_%{version}_linux_x64.tar.gz
Source1:        launcher.sh
Source2:        update-manager.sh
Source3:        grokbot-update-manager.service
Source4:        grokbot-update-manager-user-service.sh
Source5:        org.grokbot.linux.update.policy
Source6:        update-builder.tar.gz
Source7:        VERSION
Source8:        BUILD_ID

# Bundled Electron: debuginfo/strip break the binary and take minutes.
%global debug_package %{nil}
%global __strip /bin/true
%global _build_id_links none
%global __brp_check_rpaths %{nil}
# Keep #!/bin/sh on the launcher; Fedora's brp would rewrite it to /usr/bin/sh.
%global __brp_mangle_shebangs %{nil}

# Do not autodetect Requires/Provides from bundled .so / .node files.
AutoReq:        no
AutoProv:       no

ExclusiveArch:  x86_64

BuildRequires:  coreutils
BuildRequires:  desktop-file-utils
BuildRequires:  findutils
BuildRequires:  systemd-rpm-macros
BuildRequires:  tar
%{!?_userunitdir: %global _userunitdir /usr/lib/systemd/user}

Requires:       /bin/sh
Requires:       alsa-lib
Requires:       at-spi2-atk
Requires:       at-spi2-core
Requires:       ca-certificates
Requires:       cairo
Requires:       cups-libs
Requires:       dbus-libs
Requires:       expat
Requires:       gtk3
Requires:       hicolor-icon-theme
Requires:       libX11
Requires:       libXScrnSaver
Requires:       libXcomposite
Requires:       libXdamage
Requires:       libXext
Requires:       libXfixes
Requires:       libXrandr
Requires:       libXtst
Requires:       libatomic
Requires:       libdrm
Requires:       libnotify
Requires:       libsecret
Requires:       libuuid
Requires:       libwayland-client
Requires:       libxcb
Requires:       libxkbcommon
Requires:       mesa-libEGL
Requires:       mesa-libGL
Requires:       mesa-libgbm
Requires:       nspr
Requires:       nss
Requires:       pango
Requires:       pulseaudio-libs
Requires:       vulkan-loader
Requires:       xdg-utils
%if 0%{?package_with_updater}
Requires:       curl
Requires:       desktop-file-utils
Requires:       dpkg
Requires:       polkit
Requires:       python3
Requires:       rpm-build
Requires:       tar
Requires:       util-linux
Requires:       xz
%endif

Provides:       grok-bot-linux = %{version}-%{release}
# Official Cursor linux RPM (Package: grok-bot) would collide on /usr/bin/sand.
Conflicts:      grok-bot

%description
Unofficial Grok Bot Linux port. Fedora/RHEL package of Cursor's unpublished
linux-x64 Grok Bot. Not affiliated with Cursor or xAI. Grok Bot remains
proprietary; this package only wraps the upstream .deb.

Installs the slimmed Electron tree under /usr/share/grok-bot-linux and a launcher
that injects RAM flags plus --no-sandbox. Computer view needs --no-sandbox
because of an upstream <webview> shared-memory crash
(FATAL:platform_shared_memory_region_posix.cc).
%if 0%{?package_with_updater}
Local updates check Cursor's feeds, rebuild this RPM, and wait for the
app to exit before dnf install.
%else
This package was built without grokbot-update-manager. Update from a
trusted checkout with make update-native.
%endif

%prep
%setup -q -n Grok_Bot_%{version}_linux_x64
chmod -R u+rwX,go+rX,go-w .

%install
install -dm755 %{buildroot}%{_datadir}/grok-bot-linux \
               %{buildroot}%{_bindir} \
               %{buildroot}%{_datadir}/applications \
               %{buildroot}%{_datadir}/icons/hicolor/256x256/apps \
               %{buildroot}%{_licensedir}/%{name}

cp -a . %{buildroot}%{_datadir}/grok-bot-linux/
# Always ship the repo launcher so RPM rebuilds pick up flag fixes.
install -m755 %{SOURCE1} %{buildroot}%{_datadir}/grok-bot-linux/grok-bot-linux
rm -f %{buildroot}%{_datadir}/grok-bot-linux/grok-bot.desktop \
      %{buildroot}%{_datadir}/grok-bot-linux/grok-bot-linux.desktop \
      %{buildroot}%{_datadir}/grok-bot-linux/sand.desktop \
      %{buildroot}%{_datadir}/grok-bot-linux/grok-bot
ln -sf grok-bot-linux %{buildroot}%{_datadir}/grok-bot-linux/sand
install -m644 %{SOURCE7} %{buildroot}%{_datadir}/grok-bot-linux/VERSION
install -m644 %{SOURCE8} %{buildroot}%{_datadir}/grok-bot-linux/BUILD_ID

if [ ! -x %{buildroot}%{_datadir}/grok-bot-linux/grok-bot.bin ]; then
  echo "error: grok-bot.bin missing from tarball" >&2
  exit 1
fi

ln -sf ../share/grok-bot-linux/grok-bot-linux %{buildroot}%{_bindir}/grok-bot-linux
ln -sf grok-bot-linux %{buildroot}%{_bindir}/sand

%if 0%{?package_with_updater}
install -m755 %{SOURCE2} %{buildroot}%{_bindir}/grokbot-update-manager
install -dm755 %{buildroot}%{_userunitdir} \
               %{buildroot}%{_datadir}/polkit-1/actions
install -m644 %{SOURCE3} %{buildroot}%{_userunitdir}/grokbot-update-manager.service
install -m644 %{SOURCE5} %{buildroot}%{_datadir}/polkit-1/actions/org.grokbot.linux.update.policy
tar -C %{buildroot}%{_datadir}/grok-bot-linux -xzf %{SOURCE6}
install -m755 %{SOURCE4} \
  %{buildroot}%{_datadir}/grok-bot-linux/update-builder/packaging/grokbot-update-manager-user-service.sh
%endif

cat > %{buildroot}%{_datadir}/applications/grok-bot-linux.desktop <<'EOF'
[Desktop Entry]
Name=Grok Bot Linux
GenericName=Grok Bot Linux
Comment=Grok Bot desktop agent (low-RAM Linux port)
Exec=/usr/share/grok-bot-linux/grok-bot-linux %U
Icon=grok-bot-linux
Type=Application
Categories=Utility;
Terminal=false
StartupNotify=true
StartupWMClass=grok-bot
MimeType=x-scheme-handler/sand;x-scheme-handler/grokbot;
X-GNOME-UsesNotifications=true
EOF
%if 0%{?package_with_updater}
cat >> %{buildroot}%{_datadir}/applications/grok-bot-linux.desktop <<'EOF'
Actions=CheckForUpdates;

[Desktop Action CheckForUpdates]
Name=Check for updates
Exec=/usr/bin/grokbot-update-manager check-now
EOF
%endif
cat > %{buildroot}%{_datadir}/applications/sand.desktop <<'EOF'
[Desktop Entry]
Name=Grok Bot Linux
Comment=Grok Bot desktop agent (low-RAM Linux port)
Exec=/usr/share/grok-bot-linux/grok-bot-linux %U
Icon=grok-bot-linux
Type=Application
NoDisplay=true
StartupNotify=true
StartupWMClass=grok-bot
X-GNOME-UsesNotifications=true
EOF
desktop-file-validate %{buildroot}%{_datadir}/applications/grok-bot-linux.desktop
desktop-file-validate %{buildroot}%{_datadir}/applications/sand.desktop
desktop-file-install --dir=%{buildroot}%{_datadir}/applications \
  %{buildroot}%{_datadir}/applications/grok-bot-linux.desktop \
  %{buildroot}%{_datadir}/applications/sand.desktop

if [ -f grok-bot.png ]; then
  install -m644 grok-bot.png \
    %{buildroot}%{_datadir}/icons/hicolor/256x256/apps/grok-bot-linux.png
fi

cat > %{buildroot}%{_licensedir}/%{name}/LICENSE <<'EOF'
Grok Bot is proprietary software of Cursor / xAI.
This package is an unofficial Linux repack of Cursor's linux-x64 .deb.
See terms at https://grok.com and inside resources/app.asar.
EOF

if [ -f %{buildroot}%{_datadir}/grok-bot-linux/chrome-sandbox ]; then
  chmod 4755 %{buildroot}%{_datadir}/grok-bot-linux/chrome-sandbox
fi

%post
/bin/touch --no-create %{_datadir}/icons/hicolor &>/dev/null || :
gtk-update-icon-cache %{_datadir}/icons/hicolor &>/dev/null || :
update-desktop-database -q %{_datadir}/applications &>/dev/null || :
%if 0%{?package_with_updater}
SERVICE_HELPER=%{_datadir}/grok-bot-linux/update-builder/packaging/grokbot-update-manager-user-service.sh
if [ -f "$SERVICE_HELPER" ]; then
  . "$SERVICE_HELPER"
  if [ "${1:-0}" -eq 1 ]; then
    grokbot_ensure_user_service_running || true
  else
    grokbot_start_enabled_user_service || true
  fi
fi
%endif

%preun
%if 0%{?package_with_updater}
SERVICE_HELPER=%{_datadir}/grok-bot-linux/update-builder/packaging/grokbot-update-manager-user-service.sh
if [ -f "$SERVICE_HELPER" ]; then
  . "$SERVICE_HELPER"
  if [ "${1:-1}" -eq 0 ]; then
    grokbot_cleanup_user_service stop || true
    grokbot_cleanup_user_service disable || true
  fi
fi
%endif

%postun
/bin/touch --no-create %{_datadir}/icons/hicolor &>/dev/null || :
gtk-update-icon-cache %{_datadir}/icons/hicolor &>/dev/null || :
update-desktop-database -q %{_datadir}/applications &>/dev/null || :
%if 0%{?package_with_updater}
SERVICE_HELPER=%{_datadir}/grok-bot-linux/update-builder/packaging/grokbot-update-manager-user-service.sh
if [ -f "$SERVICE_HELPER" ]; then
  . "$SERVICE_HELPER"
  grokbot_reload_user_managers || true
fi
%endif

%files
%license %{_licensedir}/%{name}/LICENSE
%{_datadir}/grok-bot-linux
%attr(4755,root,root) %{_datadir}/grok-bot-linux/chrome-sandbox
%{_bindir}/grok-bot-linux
%{_bindir}/sand
%{_datadir}/applications/grok-bot-linux.desktop
%{_datadir}/applications/sand.desktop
%{_datadir}/icons/hicolor/256x256/apps/grok-bot-linux.png
%if 0%{?package_with_updater}
%{_bindir}/grokbot-update-manager
%{_userunitdir}/grokbot-update-manager.service
%{_datadir}/polkit-1/actions/org.grokbot.linux.update.policy
%endif

%changelog
* Wed Aug 26 2026 grokbot-linux <noreply@localhost> - 0.24.0-4
- Close the titlebar X into the background; Quit from File or Ctrl+Q still exits.

* Tue Aug 25 2026 grokbot-linux <noreply@localhost> - 0.24.0-3
- Rename launcher, desktop entry, and payload dir to grok-bot-linux.

* Mon Aug 24 2026 grokbot-linux <noreply@localhost> - 0.24.0-2
- Linux desktop notifications: keep renderer awake, desktop-entry hints, sand.desktop alias.
- dnf reinstall when NEVRA is unchanged so payload rebuilds actually install.

* Mon Aug 24 2026 grokbot-linux <noreply@localhost> - 0.24.0-1
- Initial Fedora/RHEL package of the low-RAM linux-x64 Grok Bot tarball.
- Add native update manager, polkit helper, and user service.
