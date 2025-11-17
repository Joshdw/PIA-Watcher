#!/bin/bash
set -euo pipefail

# If true, attempt to automatically re-enable split tunneling via piactl
AUTO_FIX_SPLIT_TUNNEL="${AUTO_FIX_SPLIT_TUNNEL:-true}"

# Path to piactl. Adjust if piactl lives somewhere else on your system.
# Common locations: /opt/piavpn/bin/piactl or /usr/local/bin/piactl
PIACTL_BIN="${PIACTL_BIN:-/opt/piavpn/bin/piactl}"

PREFS_FILE="${PIA_PREFS_FILE:-/Library/Preferences/com.privateinternetaccess.vpn/settings.json}"
STATE_FILE="${PIA_STATE_FILE:-$HOME/.pia_split_tunnel_state}"
NOTIFY_WITH_OSASCRIPT="${PIA_NOTIFY_OSASCRIPT:-true}"

notify_split_tunnel_off() {
  local message="PIA split tunnel appears to be DISABLED."
  if [ "$NOTIFY_WITH_OSASCRIPT" = "true" ]; then
    /usr/bin/osascript -e \
      'display notification "PIA split tunnel appears to be DISABLED." with title "PIA Split Tunnel Monitor" sound name "Submarine"'
  else
    printf '[NOTIFY] %s\n' "$message"
  fi
}

# Require jq
if ! command -v jq >/dev/null 2>&1; then
  echo "jq is required but not installed" >&2
  exit 1
fi

# If PIA has never written its config yet, just exit
if [ ! -r "$PREFS_FILE" ]; then
  exit 0
fi

# Read current value, but treat jq failures as "unknown"
enabled="unknown"
if output=$(jq -r 'if .splitTunnelEnabled == true then "true" else "false" end' \
    "$PREFS_FILE" 2>/dev/null); then
  enabled="$output"
fi

if [ "$enabled" != "true" ] && [ "$enabled" != "false" ]; then
  # Could not determine state, do nothing this round
  exit 0
fi

# First run: if there is no state file yet, record baseline and exit
if [ ! -f "$STATE_FILE" ]; then
  if [ "$enabled" = "true" ]; then
    echo "on" > "$STATE_FILE" || exit 0
  else
    echo "off" > "$STATE_FILE" || exit 0
  fi
  exit 0
fi

# Track last seen state so we do not spam notifications
last_state="unknown"
if last_state_content=$(cat "$STATE_FILE" 2>/dev/null); then
  last_state="$last_state_content"
fi

# Map enabled flag to on/off
if [ "$enabled" = "true" ]; then
  # Split tunnel is on
  if [ "$last_state" != "on" ]; then
    echo "on" > "$STATE_FILE" || true
  fi
  exit 0
fi

# Split tunnel is off here

# Optionally auto fix it using piactl
if [ "$AUTO_FIX_SPLIT_TUNNEL" = "true" ]; then
  if [ -x "$PIACTL_BIN" ]; then
    # Attempt to re-enable split tunnel.
    if "$PIACTL_BIN" -u applysettings '{"splitTunnelEnabled":true}' >/dev/null 2>&1; then
      # SUCCESS: The fix command ran.
      # Optimistically update the state to "on" and exit.
      # This prevents the false "off" notification below.
      # The next script run will confirm the fix is holding.
      echo "on" > "$STATE_FILE" || true
      exit 0
    else
      # FAILURE: piactl command failed (e.g., daemon not running).
      # Proceed to the notification logic.
      echo "piactl command failed, proceeding to notify." >&2
    fi
  else
    echo "AUTO_FIX_SPLIT_TUNNEL is true but PIACTL_BIN is not executable: $PIACTL_BIN" >&2
  fi
fi

# Notify only when transitioning into the "off" state
if [ "$last_state" != "off" ]; then
  notify_split_tunnel_off
fi

echo "off" > "$STATE_FILE" || true
