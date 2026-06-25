#!/bin/zsh
set -euo pipefail

source "${0:A:h}/x_daily_lib.sh"

COLLECTOR="${PLUGIN_ROOT}/scripts/x_recent_posts_collect.py"

WORKDIR=$(json_get workdir)
INPUT=$(json_get input)
COOKIE_FILE=$(json_get cookie_file)
DAYS=$(json_get days)
MAX_PAGES=$(json_get max_pages)
SLEEP_SECONDS=$(json_get sleep)
RETRY_WAIT=$(json_get retry_wait)
PREFIX=$(json_get prefix)

LOGDIR="${WORKDIR}/logs"
STATEDIR="${WORKDIR}/state"
mkdir -p "$LOGDIR" "$STATEDIR"

STAMP=$(timestamp_compact)
TODAY=$(today_compact)
STARTED_AT=$(timestamp_iso)
LOG="${LOGDIR}/x_daily_collect_${STAMP}.log"
LATEST_MD="${WORKDIR}/${PREFIX}_近${DAYS}天汇总.md"
LATEST_JSON="${WORKDIR}/${PREFIX}_raw.json"

write_state() {
  local state_status="$1"
  local error_msg="${2:-}"
  local finished_at
  finished_at=$(timestamp_iso)
  write_json_file "$STATEDIR/latest_collect.json" "$(cat <<JSON
{
  "date": "$TODAY",
  "started_at": "$STARTED_AT",
  "finished_at": "$finished_at",
  "status": "$state_status",
  "raw_json_path": "$LATEST_JSON",
  "digest_md_path": "$LATEST_MD",
  "log_path": "$LOG",
  "error": "$error_msg"
}
JSON
)"
}

{
  echo "[$(date '+%Y-%m-%d %H:%M:%S %z')] starting x daily digest collection"
  echo "config=$CONFIG"
  echo "workdir=$WORKDIR input=$INPUT days=$DAYS max_pages=$MAX_PAGES prefix=$PREFIX"

  if [[ ! -f "$INPUT" ]]; then
    echo "missing input: $INPUT"
    write_state failed "missing input"
    exit 1
  fi
  if [[ ! -f "$COOKIE_FILE" ]]; then
    echo "warning: cookie file missing; collector may fall back or fail completeness: $COOKIE_FILE"
  fi

  "$PYTHON" "$COLLECTOR" \
    --input "$INPUT" \
    --out-dir "$WORKDIR" \
    --prefix "$PREFIX" \
    --days "$DAYS" \
    --max-pages "$MAX_PAGES" \
    --sleep "$SLEEP_SECONDS" \
    --retry-wait "$RETRY_WAIT" \
    --cookie-file "$COOKIE_FILE"

  if [[ ! -s "$LATEST_MD" || ! -s "$LATEST_JSON" ]]; then
    echo "expected output missing or empty"
    write_state failed "expected output missing or empty"
    exit 1
  fi

  write_state success ""
  echo "[$(date '+%Y-%m-%d %H:%M:%S %z')] finished x daily digest collection"
} >> "$LOG" 2>&1
