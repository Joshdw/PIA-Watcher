#!/bin/bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")" && pwd)"
CHECK_SCRIPT="$PROJECT_ROOT/check_pia_split.sh"
INSTALL_PATH="/usr/local/bin/check_pia_split.sh"
PREFS_FILE="/Library/Preferences/com.privateinternetaccess.vpn/settings.json"
START_INTERVAL="${PIA_START_INTERVAL:-60}"
PATH_EXPORT="/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"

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

TMP_SCRIPT=""
PIACTL_BIN=""
JQ_BIN=""

print_banner() {
  cat <<'EOF'
▗▄▄▖▗▄▄▄▖ ▗▄▖   ▗▖  ▗▖ ▗▄▖  ▗▄▄▖ ▗▄▖  ▗▄▄▖   ▗▖ ▗▖ ▗▄▖▗▄▄▄▖▗▄▄▖▗▖ ▗▖▗▄▄▄▖▗▄▄▖ 
▐▌ ▐▌ █  ▐▌ ▐▌  ▐▛▚▞▜▌▐▌ ▐▌▐▌   ▐▌ ▐▌▐▌      ▐▌ ▐▌▐▌ ▐▌ █ ▐▌   ▐▌ ▐▌▐▌   ▐▌ ▐▌
▐▛▀▘  █  ▐▛▀▜▌  ▐▌  ▐▌▐▛▀▜▌▐▌   ▐▌ ▐▌ ▝▀▚▖   ▐▌ ▐▌▐▛▀▜▌ █ ▐▌   ▐▛▀▜▌▐▛▀▀▘▐▛▀▚▖
▐▌  ▗▄█▄▖▐▌ ▐▌  ▐▌  ▐▌▐▌ ▐▌▝▚▄▄▖▝▚▄▞▘▗▄▄▞▘   ▐▙█▟▌▐▌ ▐▌ █ ▝▚▄▄▖▐▌ ▐▌▐▙▄▄▖▐▌ ▐▌
EOF
  printf 'PIA MACOS WATCHER installer\nCredits: Joshua Weller (https://joshdw.com)\n\n'
}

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
    die "This setup script only supports macOS."
  fi
}

ensure_not_root() {
  if [ "$EUID" -eq 0 ]; then
    die "Run this installer as your normal user (without sudo)."
  fi
}

ensure_numeric() {
  local value="$1"
  local description="$2"
  case "$value" in
    ''|*[!0-9]*) die "$description must be a positive integer." ;;
  esac
  if [ "$value" -le 0 ]; then
    die "$description must be greater than zero."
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

detect_jq() {
  if JQ_BIN="$(command -v jq 2>/dev/null)" && [ -n "$JQ_BIN" ]; then
    log_info "jq found at $JQ_BIN"
    return
  fi
  die "jq is required. Install it with 'brew install jq'."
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

  die "piactl was not located. Install the Private Internet Access desktop client so piactl is available."
}

prepare_launch_agent_dir() {
  mkdir -p "$LAUNCH_AGENT_DIR" "$LOG_DIR"
}

install_monitor_script() {
  log_info "Installing check_pia_split.sh to $INSTALL_PATH"
  TMP_SCRIPT="$(mktemp)"
  cp "$CHECK_SCRIPT" "$TMP_SCRIPT"

  if [ -n "$PIACTL_BIN" ]; then
    PIA_PATH="$PIACTL_BIN" perl -0pi -e 's|(PIACTL_BIN=")[^"]+(")|${1}$ENV{PIA_PATH}${2}|' "$TMP_SCRIPT"
  fi

  sudo install -m 755 "$TMP_SCRIPT" "$INSTALL_PATH"
  log_info "Monitor script installed with mode 755."
}

write_launch_agent() {
  log_info "Writing LaunchAgent plist to $PLIST_PATH"
  cat >"$PLIST_PATH" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$PLIST_LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>$INSTALL_PATH</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>$PATH_EXPORT</string>
    <key>HOME</key>
    <string>$HOME</string>
  </dict>
  <key>RunAtLoad</key>
  <true/>
  <key>StartInterval</key>
  <integer>$START_INTERVAL</integer>
  <key>StandardOutPath</key>
  <string>$STDOUT_LOG</string>
  <key>StandardErrorPath</key>
  <string>$STDERR_LOG</string>
</dict>
</plist>
EOF

  plutil -lint "$PLIST_PATH" >/dev/null
}

reload_launch_agent() {
  log_info "Reloading LaunchAgent $PLIST_LABEL"
  launchctl unload "$PLIST_PATH" >/dev/null 2>&1 || true
  launchctl load -w "$PLIST_PATH"
}

verify_prefs_file() {
  if [ -r "$PREFS_FILE" ]; then
    log_info "PIA settings file detected at $PREFS_FILE"
    return
  fi

  if [ -e "$PREFS_FILE" ]; then
    log_warn "PIA settings file exists but is not readable by $USER. Adjust its permissions if notifications never appear."
  else
    log_warn "PIA settings file not found yet. LaunchAgent will wait until the PIA app creates it."
  fi
}

print_summary() {
  cat <<EOF

Setup complete.
- Monitor script: $INSTALL_PATH
- LaunchAgent: $PLIST_PATH (label: $PLIST_LABEL)
- jq: $JQ_BIN
- piactl: $PIACTL_BIN

Use 'launchctl list | grep $PLIST_LABEL' to confirm it is loaded.
Initial logs: $STDOUT_LOG and $STDERR_LOG
EOF
}

main() {
  ensure_macos
  ensure_not_root
  print_banner
  ensure_numeric "$START_INTERVAL" "PIA_START_INTERVAL"
  ensure_file_exists "$CHECK_SCRIPT" "check_pia_split.sh was not found. Run this setup script from the project root."
  ensure_command launchctl "launchctl ships with macOS and must be available."
  ensure_command plutil "plutil ships with macOS and must be available."
  ensure_sudo
  detect_jq
  detect_piactl
  prepare_launch_agent_dir
  install_monitor_script
  write_launch_agent
  reload_launch_agent
  verify_prefs_file
  print_summary
}

main "$@"
