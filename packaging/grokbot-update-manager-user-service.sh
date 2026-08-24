#!/bin/sh
# Enable, start, or stop grokbot-update-manager.service for logged-in users.

SERVICE_NAME="${SERVICE_NAME:-grokbot-update-manager.service}"

grokbot_foreach_user_manager() {
  if ! command -v runuser >/dev/null 2>&1 || ! command -v systemctl >/dev/null 2>&1; then
    return
  fi

  for runtime_dir in /run/user/*; do
    [ -d "$runtime_dir" ] || continue

    uid="$(basename "$runtime_dir")"
    case "$uid" in
      '' | *[!0-9]* | 0)
        continue
        ;;
    esac

    bus="$runtime_dir/bus"
    [ -S "$bus" ] || continue

    user_name="$(getent passwd "$uid" | cut -d: -f1 || true)"
    [ -n "$user_name" ] || continue

    "$@" "$user_name" "$runtime_dir" "$bus"
  done
}

grokbot_run_systemctl_user() {
  user_name="$1"
  runtime_dir="$2"
  bus="$3"
  shift 3

  runuser -u "$user_name" -- env \
    XDG_RUNTIME_DIR="$runtime_dir" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=$bus" \
    systemctl --user "$@" >/dev/null 2>&1
}

grokbot_reload_user_managers() {
  grokbot_foreach_user_manager grokbot_reload_one_user_manager
}

grokbot_reload_one_user_manager() {
  grokbot_run_systemctl_user "$1" "$2" "$3" daemon-reload || true
}

grokbot_ensure_user_service_running() {
  grokbot_foreach_user_manager grokbot_ensure_one_user_service_running
}

grokbot_start_enabled_user_service() {
  grokbot_foreach_user_manager grokbot_start_one_enabled_user_service
}

grokbot_ensure_one_user_service_running() {
  user_name="$1"
  runtime_dir="$2"
  bus="$3"

  grokbot_run_systemctl_user "$user_name" "$runtime_dir" "$bus" daemon-reload || true

  if grokbot_run_systemctl_user "$user_name" "$runtime_dir" "$bus" is-active "$SERVICE_NAME"; then
    return
  fi

  if grokbot_run_systemctl_user "$user_name" "$runtime_dir" "$bus" is-enabled "$SERVICE_NAME"; then
    grokbot_run_systemctl_user "$user_name" "$runtime_dir" "$bus" start "$SERVICE_NAME" || true
  else
    grokbot_run_systemctl_user "$user_name" "$runtime_dir" "$bus" enable --now "$SERVICE_NAME" || true
  fi
}

grokbot_start_one_enabled_user_service() {
  user_name="$1"
  runtime_dir="$2"
  bus="$3"

  grokbot_run_systemctl_user "$user_name" "$runtime_dir" "$bus" daemon-reload || true

  if grokbot_run_systemctl_user "$user_name" "$runtime_dir" "$bus" is-active "$SERVICE_NAME"; then
    return
  fi

  if grokbot_run_systemctl_user "$user_name" "$runtime_dir" "$bus" is-enabled "$SERVICE_NAME"; then
    grokbot_run_systemctl_user "$user_name" "$runtime_dir" "$bus" start "$SERVICE_NAME" || true
  fi
}

grokbot_cleanup_user_service() {
  action="$1"
  grokbot_foreach_user_manager grokbot_cleanup_one_user_service "$action"
}

grokbot_cleanup_one_user_service() {
  action="$1"
  user_name="$2"
  runtime_dir="$3"
  bus="$4"

  grokbot_run_systemctl_user "$user_name" "$runtime_dir" "$bus" "$action" "$SERVICE_NAME" || true
  grokbot_run_systemctl_user "$user_name" "$runtime_dir" "$bus" daemon-reload || true
}
