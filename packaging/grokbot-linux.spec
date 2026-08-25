# grokbot-linux.spec — native RPM of the low-RAM linux-x64 Grok Bot tarball.
#
# Payload is dist/Grok_Bot_<ver>_linux_x64.tar.gz from scripts/port.sh.
# Build with scripts/rpm.sh so _topdir stays inside the repo.

%{!?grok_ver: %global grok_ver 0.24.0}
%{!?package_with_updater: %global package_with_updater 1}

Name:           grokbot-linux
Version:        %{grok_ver}
Release:        3%{?dist}
Summary:        Grok Bot desktop agent (unofficial Linux port)

License:        Proprietary
URL:            https://github.com/androso/grokbot-linux
Source0:        Grok_Bot_%{version}_linux_x64.tar.gz
# rpm.sh also places launcher, desktop files, update-builder.tar.gz,
# PAYLOAD_LICENSE, and stage-package-tree.sh in _sourcedir.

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

BuildRequires:  bash
BuildRequires:  coreutils
BuildRequires:  desktop-file-utils
BuildRequires:  findutils
BuildRequires:  systemd-rpm-macros
BuildRequires:  tar
%{!?_userunitdir: %global _userunitdir /usr/lib/systemd/user}

Requires:       /bin/sh
Requires:       ca-certificates
Requires:       hicolor-icon-theme
Requires:       xdg-utils
%if 0%{?suse_version}
Requires:       cairo
Requires:       gtk3
Requires:       libX11-6
Requires:       libXcomposite1
Requires:       libXdamage1
Requires:       libXext6
Requires:       libXfixes3
Requires:       libXrandr2
Requires:       libXss1
Requires:       libXtst6
Requires:       libasound2
Requires:       libatk-bridge-2_0-0
Requires:       libatomic1
Requires:       at-spi2-core
Requires:       libcups2
Requires:       libdbus-1-3
Requires:       libdrm2
Requires:       libexpat1
Requires:       libgbm1
Requires:       libnotify4
Requires:       libpulse0
Requires:       libsecret-1-0
Requires:       libuuid1
Requires:       libvulkan1
Requires:       libwayland-client0
Requires:       libxcb1
Requires:       libxkbcommon0
Requires:       Mesa-libEGL1
Requires:       Mesa-libGL1
Requires:       mozilla-nspr
Requires:       mozilla-nss
Requires:       pango
%else
Requires:       alsa-lib
Requires:       at-spi2-atk
Requires:       at-spi2-core
Requires:       cairo
Requires:       cups-libs
Requires:       dbus-libs
Requires:       expat
Requires:       gtk3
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
%endif
%if 0%{?package_with_updater}
Requires:       curl
Requires:       desktop-file-utils
Requires:       dpkg
Requires:       python3
Requires:       rpm-build
Requires:       tar
Requires:       util-linux
Requires:       xz
Requires:       polkit
%endif

Provides:       grok-bot = %{version}-%{release}
Provides:       grokbot = %{version}-%{release}
# Official Cursor linux RPM (Package: grok-bot) would collide on /usr/bin/grok-bot.
Conflicts:      grok-bot

%description
Unofficial Grok Bot Linux port. RPM of Cursor's unpublished linux-x64
Grok Bot. Not affiliated with Cursor or xAI. Grok Bot remains proprietary;
this package only wraps the upstream .deb.

Installs the slimmed Electron tree under /usr/share/grok-bot and a launcher
that injects RAM flags plus --no-sandbox. Computer view needs --no-sandbox
because of an upstream <webview> shared-memory crash
(FATAL:platform_shared_memory_region_posix.cc).
%if 0%{?package_with_updater}
Local updates check Cursor's feeds, rebuild this RPM, and wait for the
app to exit before installing the package.
%else
This package was built without grokbot-update-manager. Update from a
trusted checkout with make update-native.
%endif

%prep
%setup -q -n Grok_Bot_%{version}_linux_x64
chmod -R u+rwX,go+rX,go-w .

%install
export DESTDIR=%{buildroot}
export PREFIX=%{_prefix}
export PACKAGE_WITH_UPDATER=%{package_with_updater}
export PAYLOAD_DIR="$PWD"
export GROKBOT_PACKAGING_SOURCES=%{_sourcedir}
export USERUNIT_DIR=%{_userunitdir}
export LICENSE_DIR=%{_licensedir}/%{name}
bash %{_sourcedir}/stage-package-tree.sh

%post
/bin/touch --no-create %{_datadir}/icons/hicolor &>/dev/null || :
gtk-update-icon-cache %{_datadir}/icons/hicolor &>/dev/null || :
update-desktop-database -q %{_datadir}/applications &>/dev/null || :
%if 0%{?package_with_updater}
SERVICE_HELPER=%{_datadir}/grok-bot/update-builder/packaging/grokbot-update-manager-user-service.sh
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
SERVICE_HELPER=%{_datadir}/grok-bot/update-builder/packaging/grokbot-update-manager-user-service.sh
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
SERVICE_HELPER=%{_datadir}/grok-bot/update-builder/packaging/grokbot-update-manager-user-service.sh
if [ -f "$SERVICE_HELPER" ]; then
  . "$SERVICE_HELPER"
  grokbot_reload_user_managers || true
fi
%endif

%files
%license %{_licensedir}/%{name}/LICENSE
%{_datadir}/grok-bot
%attr(4755,root,root) %{_datadir}/grok-bot/chrome-sandbox
%{_bindir}/grok-bot
%{_bindir}/grokbot
%{_bindir}/sand
%{_datadir}/applications/grok-bot.desktop
%{_datadir}/applications/sand.desktop
%{_datadir}/icons/hicolor/256x256/apps/grok-bot.png
%if 0%{?package_with_updater}
%{_bindir}/grokbot-update-manager
%{_userunitdir}/grokbot-update-manager.service
%{_datadir}/polkit-1/actions/org.grokbot.linux.update.policy
%endif

%changelog
* Tue Aug 25 2026 grokbot-linux <noreply@localhost> - 0.24.0-3
- Native Debian and Arch packages share this payload layout.
- openSUSE Requires names; zypper can install the RPM.

* Mon Aug 24 2026 grokbot-linux <noreply@localhost> - 0.24.0-2
- Linux desktop notifications: keep renderer awake, desktop-entry hints, sand.desktop alias.
- dnf reinstall when NEVRA is unchanged so payload rebuilds actually install.

* Mon Aug 24 2026 grokbot-linux <noreply@localhost> - 0.24.0-1
- Initial Fedora package of the low-RAM linux-x64 Grok Bot tarball.
- Add native update manager, polkit helper, and user service.
