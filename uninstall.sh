#!/bin/bash
set -euo pipefail

INSTALL_PATH="/usr/local/bin/check_pia_split.sh"
STATE_FILE="$HOME/.pia_split_tunnel_state"

USER_LOWER="$(printf '%s' "$USER" | tr '[:upper:]' '[:lower:]')"
SANITIZED_USER="$(printf '%s' "$USER_LOWER" | tr -c 'a-z0-9' '-')"
SANITIZED_USER="$(printf '%s' "$SANITIZED_USER" | sed -E 's/^-+//; s/-+$//; s/-{2,}/-/g')"
if [ -z "$SANITIZED_USER" ]; then
  SANITIZED_USER="localuser"
fi

LAUNCH_AGENT_DIR="$HOME/Library/LaunchAgents"
LOG_DIR="$HOME/Library/Logs"
PLIST_LABEL="com.${SANITIZED_USER}.pia-split-tunnel-monitor"
PLIST_PATH="$LAUNCH_AGENT_DIR/${PLIST_LABEL}.plist"
STDOUT_LOG="$LOG_DIR/pia-split-tunnel-monitor.log"
STDERR_LOG="$LOG_DIR/pia-split-tunnel-monitor.err"

log_info() {
  printf '[INFO] %s\n' "$*"
}

log_warn() {
  printf '[WARN] %s\n' "$*"
}

log_error() {
  printf '[ERROR] %s\n' "$*"
}

die() {
  log_error "$1"
  exit 1
}

ensure_macos() {
  if [ "$(uname -s)" != "Darwin" ]; then
    die "This uninstall script only supports macOS."
  fi
}

ensure_not_root() {
  if [ "$EUID" -eq 0 ]; then
    die "Run this uninstall script as your normal user (without sudo)."
  fi
}

ensure_command() {
  local cmd="$1"
  local help="$2"
  if ! command -v "$cmd" >/dev/null 2>&1; then
    die "$cmd is required. $help"
  fi
}

ensure_sudo() {
  ensure_command sudo "Install the Xcode Command Line Tools to obtain sudo."
  if sudo -n true >/dev/null 2>&1; then
    sudo -v >/dev/null 2>&1
    return
  fi
  log_info "Requesting sudo credentials..."
  sudo -v >/dev/null 2>&1 || die "Unable to acquire sudo credentials."
}

remove_launch_agent() {
  if [ ! -f "$PLIST_PATH" ]; then
    log_warn "LaunchAgent not found at $PLIST_PATH"
    return
  fi

  log_info "Unloading LaunchAgent $PLIST_LABEL"
  launchctl unload "$PLIST_PATH" >/dev/null 2>&1 || true
  rm -f "$PLIST_PATH"
  log_info "LaunchAgent removed."
}

remove_installed_script() {
  if [ ! -f "$INSTALL_PATH" ]; then
    log_warn "Monitor script not present at $INSTALL_PATH"
    return
  fi

  log_info "Removing monitor script at $INSTALL_PATH"
  sudo rm -f "$INSTALL_PATH"
}

remove_state_file() {
  if [ -f "$STATE_FILE" ]; then
    log_info "Removing state file $STATE_FILE"
    rm -f "$STATE_FILE"
  fi
}

remove_logs() {
  local removed_any=false
  for log_file in "$STDOUT_LOG" "$STDERR_LOG"; do
    if [ -f "$log_file" ]; then
      log_info "Deleting log file $log_file"
      rm -f "$log_file"
      removed_any=true
    fi
  done

  if [ "$removed_any" = false ]; then
    log_warn "No log files to remove in $LOG_DIR"
  fi
}

print_summary() {
  cat <<EOF

Uninstall complete.
- Removed LaunchAgent label: $PLIST_LABEL (if present)
- Removed monitor script from: $INSTALL_PATH
- Deleted state/log files under: $HOME

You can verify with 'launchctl list | grep $PLIST_LABEL' to ensure nothing remains.
EOF
}

main() {
  ensure_macos
  ensure_not_root
  ensure_command launchctl "launchctl ships with macOS and must be available."
  ensure_sudo
  remove_launch_agent
  remove_installed_script
  remove_state_file
  remove_logs
  print_summary
}

main "$@"
