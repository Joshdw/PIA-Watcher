#!/bin/bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")" && pwd)"
CHECK_SCRIPT="$PROJECT_ROOT/check_pia_split.sh"

if [ ! -x "$CHECK_SCRIPT" ]; then
  echo "check_pia_split.sh is missing or not executable. Run this script from the project root." >&2
  exit 1
fi

TMP_DIR="$(mktemp -d)"
PREFS_FILE="$TMP_DIR/settings.json"
STATE_FILE="$TMP_DIR/state"

cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

write_prefs() {
  local enabled="$1"
  cat >"$PREFS_FILE" <<JSON
{
  "splitTunnelEnabled": $enabled
}
JSON
}

run_case() {
  local description="$1"
  local enabled_value="$2"
  printf '\n[%s] (splitTunnelEnabled=%s)\n' "$description" "$enabled_value"
  write_prefs "$enabled_value"

  if AUTO_FIX_SPLIT_TUNNEL="false" \
    PIA_PREFS_FILE="$PREFS_FILE" \
    PIA_STATE_FILE="$STATE_FILE" \
    PIA_NOTIFY_OSASCRIPT="false" \
    "$CHECK_SCRIPT"; then
    echo "Result: success"
  else
    local status=$?
    echo "Result: failure (exit code $status)"
  fi
}

cat <<EOF
This test harness runs check_pia_split.sh against a temporary, fake PIA settings file.
Notifications are echoed to stdout instead of triggering macOS banners, and the state
file lives under $STATE_FILE.
EOF

run_case "Initial baseline" true
run_case "No change (still enabled)" true
run_case "Simulated failure (disabled)" false
run_case "Still disabled" false
run_case "Recovered (enabled again)" true

printf '\nTemporary files cleaned up from %s\n' "$TMP_DIR"
