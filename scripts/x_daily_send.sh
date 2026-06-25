#!/bin/zsh
set -euo pipefail

source "${0:A:h}/x_daily_lib.sh"

DRY_RUN=0
if [[ "${1:-}" == "--dry-run" ]]; then
  DRY_RUN=1
fi

WORKDIR=$(json_get workdir)
PREFIX=$(json_get prefix)
DAYS=$(json_get days)
RECIPIENT_TYPE=$(json_get recipient.type)
RECIPIENT_ID=$(json_get_default recipient.id "")
LOGDIR="${WORKDIR}/logs"
STATEDIR="${WORKDIR}/state"
mkdir -p "$LOGDIR" "$STATEDIR"

STAMP=$(timestamp_compact)
TODAY=$(today_compact)
STARTED_AT=$(timestamp_iso)
LOG="${LOGDIR}/x_daily_send_${STAMP}.log"
COLLECT_STATE="${STATEDIR}/latest_collect.json"
ANALYSIS_STATE="${STATEDIR}/latest_analysis.json"
SEND_STATE="${STATEDIR}/latest_send.json"
DIGEST_MD="${WORKDIR}/${PREFIX}_近${DAYS}天汇总.md"
RAW_JSON="${WORKDIR}/${PREFIX}_raw.json"
ANALYSIS_MD="${WORKDIR}/${PREFIX}_analysis_${TODAY}.md"
ANALYSIS_HTML="${WORKDIR}/${PREFIX}_analysis_${TODAY}.html"
ANALYSIS_HTML_LATEST="${WORKDIR}/${PREFIX}_analysis_latest.html"

recipient_args() {
  if [[ "$RECIPIENT_TYPE" == "user" ]]; then
    print -- "--user-id" "$RECIPIENT_ID"
  elif [[ "$RECIPIENT_TYPE" == "chat" ]]; then
    print -- "--chat-id" "$RECIPIENT_ID"
  else
    echo "invalid recipient.type: $RECIPIENT_TYPE" >&2
    return 1
  fi
}

write_state() {
  local state_status="$1"
  local error_msg="${2:-}"
  local finished_at
  finished_at=$(timestamp_iso)
  write_json_file "$SEND_STATE" "$(cat <<JSON
{
  "date": "$TODAY",
  "started_at": "$STARTED_AT",
  "finished_at": "$finished_at",
  "status": "$state_status",
  "dry_run": $([[ "$DRY_RUN" == "1" ]] && echo true || echo false),
  "digest_md_path": "$DIGEST_MD",
  "analysis_md_path": "$ANALYSIS_MD",
  "analysis_html_path": "$ANALYSIS_HTML",
  "analysis_html_latest_path": "$ANALYSIS_HTML_LATEST",
  "log_path": "$LOG",
  "error": "$error_msg"
}
JSON
)"
}

state_value() {
  local file="$1"
  local key="$2"
  "$PYTHON" - "$file" "$key" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as handle:
    data = json.load(handle)
cur = data
for part in sys.argv[2].split('.'):
    cur = cur[part]
print(cur)
PY
}

send_text() {
  local text="$1"
  local args
  args=($(recipient_args))
  if [[ "$DRY_RUN" == "1" ]]; then
    lark-cli im +messages-send --as bot "${args[@]}" --text "$text" --dry-run
  else
    lark-cli im +messages-send --as bot "${args[@]}" --text "$text"
  fi
}

send_markdown() {
  local markdown_path="$1"
  local title="$2"
  local args
  args=($(recipient_args))
  local body
  body=$(cat "$markdown_path")
  if [[ "$DRY_RUN" == "1" ]]; then
    lark-cli im +messages-send --as bot "${args[@]}" --markdown "**${title}**\n\n${body}" --dry-run
  else
    lark-cli im +messages-send --as bot "${args[@]}" --markdown "**${title}**\n\n${body}"
  fi
}

send_file() {
  local file_path="$1"
  local args
  args=($(recipient_args))
  local file_name
  file_name="${file_path:t}"
  if [[ "$DRY_RUN" == "1" ]]; then
    (cd "$WORKDIR" && lark-cli im +messages-send --as bot "${args[@]}" --file "$file_name" --dry-run)
  else
    (cd "$WORKDIR" && lark-cli im +messages-send --as bot "${args[@]}" --file "$file_name")
  fi
}

upload_html_to_drive() {
  local html_path="$1"
  local html_name
  html_name="${html_path:t}"
  if [[ "$DRY_RUN" == "1" ]]; then
    echo "DRY RUN: would upload $html_name to Feishu Drive" >&2
    print -- "https://example.invalid/lark-file-dry-run"
    return 0
  fi
  local upload_output
  upload_output=$(cd "$WORKDIR" && lark-cli drive +upload --as user --file "./$html_name" --name "${TODAY} X Daily Digest 分析.html" --format json)
  echo "$upload_output" >&2
  UPLOAD_OUTPUT="$upload_output" "$PYTHON" - <<'PY'
import json, os
text = os.environ.get('UPLOAD_OUTPUT', '')
start = text.find('{')
end = text.rfind('}')
if start < 0 or end < start:
    raise SystemExit('upload output did not contain JSON')
data = json.loads(text[start:end + 1])
url = data.get('data', {}).get('url')
if not url:
    raise SystemExit('upload output did not contain data.url')
print(url)
PY
}

fail_alert() {
  local phase="$1"
  local reason="$2"
  local message="X Daily Digest 失败告警\n\n日期：${TODAY}\n阶段：${phase}\n原因：${reason}\n日志：${LOG}\n\n已按安全规则停止发送 digest/analysis 文件，避免推送旧数据或半成品。"
  echo "$message"
  if [[ "$RECIPIENT_TYPE" != "none" ]]; then
    send_text "$message"
  fi
  write_state failed "${phase}: ${reason}"
}

{
  echo "[$(date '+%Y-%m-%d %H:%M:%S %z')] starting x daily digest send dry_run=$DRY_RUN"
  echo "config=$CONFIG workdir=$WORKDIR recipient=$RECIPIENT_TYPE:$RECIPIENT_ID"

  if [[ ! -s "$COLLECT_STATE" ]]; then
    fail_alert collect "missing latest_collect.json"
    exit 1
  fi
  collect_date=$(state_value "$COLLECT_STATE" date)
  collect_status=$(state_value "$COLLECT_STATE" status)
  if [[ "$collect_date" != "$TODAY" || "$collect_status" != "success" ]]; then
    fail_alert collect "latest collection is not successful for today: date=${collect_date}, status=${collect_status}"
    exit 1
  fi
  if [[ ! -s "$DIGEST_MD" || ! -s "$RAW_JSON" ]]; then
    fail_alert collect "digest markdown or raw json missing/empty"
    exit 1
  fi

  if ! "${PLUGIN_ROOT}/scripts/x_daily_analyze.sh"; then
    fail_alert analysis "analysis script failed"
    exit 1
  fi
  if [[ ! -s "$ANALYSIS_STATE" ]]; then
    fail_alert analysis "missing latest_analysis.json"
    exit 1
  fi
  analysis_date=$(state_value "$ANALYSIS_STATE" date)
  analysis_status=$(state_value "$ANALYSIS_STATE" status)
  if [[ "$analysis_date" != "$TODAY" || "$analysis_status" != "success" ]]; then
    fail_alert analysis "latest analysis is not successful for today: date=${analysis_date}, status=${analysis_status}"
    exit 1
  fi
  if [[ ! -s "$ANALYSIS_MD" ]]; then
    fail_alert analysis "analysis markdown missing/empty"
    exit 1
  fi
  if [[ ! -s "$ANALYSIS_HTML" || ! -s "$ANALYSIS_HTML_LATEST" ]]; then
    fail_alert analysis "analysis html missing/empty"
    exit 1
  fi

  if [[ "$RECIPIENT_TYPE" == "none" ]]; then
    echo "recipient.type=none; skipping Feishu/Lark upload and bot send"
    echo "local analysis markdown: $ANALYSIS_MD"
    echo "local analysis html: $ANALYSIS_HTML_LATEST"
    write_state success ""
    echo "[$(date '+%Y-%m-%d %H:%M:%S %z')] finished x daily digest local-only run: $ANALYSIS_HTML_LATEST"
    exit 0
  fi

  html_url=$(upload_html_to_drive "$ANALYSIS_HTML_LATEST")
  send_text "X Daily Digest ${TODAY}：${html_url}"
  write_state success ""
  echo "[$(date '+%Y-%m-%d %H:%M:%S %z')] finished x daily digest send: $html_url"
} >> "$LOG" 2>&1
