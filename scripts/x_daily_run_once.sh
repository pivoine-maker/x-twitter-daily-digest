#!/bin/zsh
set -euo pipefail

DRY_RUN_FLAG=""
if [[ "${1:-}" == "--dry-run" ]]; then
  DRY_RUN_FLAG="--dry-run"
fi

SCRIPT_DIR="${0:A:h}"
"${SCRIPT_DIR}/x_daily_collect.sh"
"${SCRIPT_DIR}/x_daily_send.sh" $DRY_RUN_FLAG
