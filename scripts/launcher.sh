#!/bin/sh
set -eu
HERE=$(dirname "$(readlink -f "$0")")
BIN="$HERE/grok-bot.bin"
export CHROME_DESKTOP="${CHROME_DESKTOP:-grok-bot-linux.desktop}"

# Electron's Linux libnotify path sets the desktop-entry hint from
# CHROME_DESKTOP / BAMF_DESKTOP_FILE_HINT. The app package name is
# "sand", so also keep sand.desktop installed as a hidden alias.
if [ -z "${BAMF_DESKTOP_FILE_HINT:-}" ]; then
  if [ -f /usr/share/applications/grok-bot-linux.desktop ]; then
    export BAMF_DESKTOP_FILE_HINT=/usr/share/applications/grok-bot-linux.desktop
  elif [ -f "$HERE/grok-bot-linux.desktop" ]; then
    export BAMF_DESKTOP_FILE_HINT="$HERE/grok-bot-linux.desktop"
  fi
fi
if [ -z "${GIO_LAUNCHED_DESKTOP_FILE:-}" ] && [ -n "${BAMF_DESKTOP_FILE_HINT:-}" ]; then
  export GIO_LAUNCHED_DESKTOP_FILE="$BAMF_DESKTOP_FILE_HINT"
fi

# Required: upstream Electron crash-loops sandboxed <webview> (Computer view)
# with FATAL:platform_shared_memory_region_posix.cc. Same bug as the official
# .deb on Ubuntu. Do not drop this flag.
# --js-flags must be one switch with spaces. Electron 42's V8 treats a
# comma-joined value as a single unknown flag.
#
# Keep the UI renderer awake. Grok Bot builds OS notifications in the main
# process from agent events that arrive through the renderer. Chromium
# otherwise freezes occluded renderers, so those events never fire.
set -- --no-sandbox \
  --disable-crash-reporter \
  --disable-breakpad \
  --disable-extensions \
  --disable-component-update \
  --disable-sync \
  --disable-default-apps \
  --disable-domain-reliability \
  --disable-client-side-phishing-detection \
  --disable-renderer-backgrounding \
  --disable-background-timer-throttling \
  --disable-backgrounding-occluded-windows \
  --disable-features=SpareRendererForSitePerProcess,BackForwardCache,Translate,MediaRouter,DialMediaRouteProvider,OptimizationHints,AutofillServerCommunication,CalculateNativeWinOcclusion,CertificateTransparencyComponentUpdater,InterestFeedV2,Vulkan,AudioServiceOutOfProcess \
  --renderer-process-limit=3 \
  --js-flags="--optimize-for-size --max-old-space-size=384 --max-semi-space-size=4" \
  --disk-cache-size=10485760 \
  --no-first-run \
  --no-default-browser-check \
  "$@"

if [ -n "${WAYLAND_DISPLAY:-}" ]; then
  set -- --ozone-platform-hint=auto --enable-features=WaylandWindowDecorations "$@"
fi

# GPU stays ON by default. --disable-gpu falls back to SwiftShader and often
# raises RSS on Linux. Opt out only when the user asks.
if [ "${GROKBOT_DISABLE_GPU:-}" = "1" ]; then
  set -- --disable-gpu --disable-gpu-compositing "$@"
fi

exec "$BIN" "$@"
