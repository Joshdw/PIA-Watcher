#!/bin/bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")" && pwd)"
CHECK_SCRIPT="$PROJECT_ROOT/check_pia_split.sh"
INSTALL_PATH="/usr/local/bin/check_pia_split.sh"

USER_LOWER="$(printf '%s' "$USER" | tr '[:upper:]' '[:lower:]')"
SANITIZED_USER="$(printf '%s' "$USER_LOWER" | tr -c 'a-z0-9' '-')"
SANITIZED_USER="$(printf '%s' "$SANITIZED_USER" | sed -E 's/^-+//; s/-+$//; s/-{2,}/-/g')"
if [ -z "$SANITIZED_USER" ]; then
  SANITIZED_USER="localuser"
fi

LAUNCH_AGENT_DIR="$HOME/Library/LaunchAgents"
PLIST_LABEL="com.${SANITIZED_USER}.pia-split-tunnel-monitor"
PLIST_PATH="$LAUNCH_AGENT_DIR/${PLIST_LABEL}.plist"

TMP_SCRIPT=""
PIACTL_BIN=""

cleanup() {
  if [ -n "$TMP_SCRIPT" ] && [ -f "$TMP_SCRIPT" ]; then
    rm -f "$TMP_SCRIPT"
  fi
}
trap cleanup EXIT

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
    die "This update script only supports macOS."
  fi
}

ensure_not_root() {
  if [ "$EUID" -eq 0 ]; then
    die "Run this update script as your normal user (without sudo)."
  fi
}

ensure_file_exists() {
  local path="$1"
  local message="$2"
  if [ ! -f "$path" ]; then
    die "$message"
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

detect_piactl() {
  local candidate
  if candidate="$(command -v piactl 2>/dev/null)" && [ -n "$candidate" ]; then
    if [ -x "$candidate" ]; then
      PIACTL_BIN="$candidate"
      log_info "piactl found at $PIACTL_BIN"
      return
    fi
  fi

  for candidate in \
    "/opt/piavpn/bin/piactl" \
    "/usr/local/bin/piactl" \
    "/Applications/Private Internet Access.app/Contents/MacOS/piactl"; do
    if [ -x "$candidate" ]; then
      PIACTL_BIN="$candidate"
      log_info "piactl found at $PIACTL_BIN"
      return
    fi
  done

  die "piactl was not located. Install or repair the Private Internet Access desktop client."
}

install_monitor_script() {
  log_info "Updating check_pia_split.sh at $INSTALL_PATH"
  TMP_SCRIPT="$(mktemp)"
  cp "$CHECK_SCRIPT" "$TMP_SCRIPT"

  if [ -n "$PIACTL_BIN" ]; then
    PIA_PATH="$PIACTL_BIN" perl -0pi -e 's|(PIACTL_BIN=")[^"]+(")|${1}$ENV{PIA_PATH}${2}|' "$TMP_SCRIPT"
  fi

  sudo install -m 755 "$TMP_SCRIPT" "$INSTALL_PATH"
  log_info "Monitor script refreshed."
}

reload_launch_agent() {
  if [ ! -f "$PLIST_PATH" ]; then
    log_warn "LaunchAgent not found at $PLIST_PATH. Run ./setup.sh first."
    return
  fi

  log_info "Reloading LaunchAgent $PLIST_LABEL"
  launchctl unload "$PLIST_PATH" >/dev/null 2>&1 || true
  launchctl load -w "$PLIST_PATH"
}

print_summary() {
  cat <<EOF

Update complete.
- Installed script refreshed at: $INSTALL_PATH
- LaunchAgent label handled: $PLIST_LABEL

Use 'launchctl list | grep $PLIST_LABEL' to confirm it is active.
EOF
}

main() {
  ensure_macos
  ensure_not_root
  ensure_file_exists "$CHECK_SCRIPT" "check_pia_split.sh not found. Run from the project root."
  ensure_command launchctl "launchctl ships with macOS and must be available."
  ensure_sudo
  detect_piactl
  install_monitor_script
  reload_launch_agent
  print_summary
}

main "$@"
