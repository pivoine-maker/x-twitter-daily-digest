#!/bin/zsh
set -euo pipefail

COLLECT_LABEL="io.github.x-twitter-daily-digest.collect"
SEND_LABEL="io.github.x-twitter-daily-digest.send"
LAUNCH_AGENTS="$HOME/Library/LaunchAgents"

unload_label() {
  local label="$1"
  local plist="$LAUNCH_AGENTS/${label}.plist"
  launchctl bootout "gui/$(id -u)" "$plist" >/dev/null 2>&1 || true
  launchctl remove "$label" >/dev/null 2>&1 || true
  rm -f "$plist"
}

unload_label "$COLLECT_LABEL"
unload_label "$SEND_LABEL"

echo "Uninstalled launchd jobs:"
echo "  ${COLLECT_LABEL}"
echo "  ${SEND_LABEL}"
echo "Data, logs, config, and old wrapper files were left untouched."
