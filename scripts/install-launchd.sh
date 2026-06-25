#!/bin/zsh
set -euo pipefail

source "${0:A:h}/x_daily_lib.sh"

COLLECT_LABEL="io.github.x-twitter-daily-digest.collect"
SEND_LABEL="io.github.x-twitter-daily-digest.send"
LAUNCH_AGENTS="$HOME/Library/LaunchAgents"
mkdir -p "$LAUNCH_AGENTS"

collect_hour=$(json_get schedule.collect.hour)
collect_minute=$(json_get schedule.collect.minute)
workdir=$(json_get workdir)
logdir="${workdir}/logs"
mkdir -p "$logdir"

unload_label() {
  local label="$1"
  local plist="$LAUNCH_AGENTS/${label}.plist"
  launchctl bootout "gui/$(id -u)" "$plist" >/dev/null 2>&1 || true
  launchctl remove "$label" >/dev/null 2>&1 || true
}

render_plist() {
  local label="$1"
  local script="$2"
  local hour="$3"
  local minute="$4"
  local stdout_log="$5"
  local stderr_log="$6"
  local plist="$LAUNCH_AGENTS/${label}.plist"
  cat > "$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${label}</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/zsh</string>
    <string>${script}</string>
  </array>
  <key>StartCalendarInterval</key>
  <dict>
    <key>Hour</key>
    <integer>${hour}</integer>
    <key>Minute</key>
    <integer>${minute}</integer>
  </dict>
  <key>WorkingDirectory</key>
  <string>${PLUGIN_ROOT}</string>
  <key>StandardOutPath</key>
  <string>${stdout_log}</string>
  <key>StandardErrorPath</key>
  <string>${stderr_log}</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
  </dict>
</dict>
</plist>
EOF
  plutil -lint "$plist" >/dev/null
}

unload_label "$COLLECT_LABEL"
unload_label "$SEND_LABEL"

render_plist "$COLLECT_LABEL" "${PLUGIN_ROOT}/scripts/x_daily_run_once.sh" "$collect_hour" "$collect_minute" "${logdir}/launchd_collect.out.log" "${logdir}/launchd_collect.err.log"
rm -f "$LAUNCH_AGENTS/${SEND_LABEL}.plist"

launchctl bootstrap "gui/$(id -u)" "$LAUNCH_AGENTS/${COLLECT_LABEL}.plist"
launchctl enable "gui/$(id -u)/${COLLECT_LABEL}" >/dev/null 2>&1 || true

echo "Installed launchd job:"
echo "  ${COLLECT_LABEL} at ${collect_hour}:${collect_minute} (collect -> analyze -> send)"
echo "Plist:"
echo "  $LAUNCH_AGENTS/${COLLECT_LABEL}.plist"
