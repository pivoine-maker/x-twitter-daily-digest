#!/bin/zsh

set -euo pipefail

PLUGIN_ROOT="${0:A:h:h}"
CONFIG="${PLUGIN_ROOT}/config/config.json"
PYTHON="${PYTHON:-/opt/homebrew/bin/python3}"
if [[ ! -x "$PYTHON" ]]; then
  PYTHON="/usr/bin/python3"
fi

json_get() {
  "$PYTHON" - "$CONFIG" "$PLUGIN_ROOT" "$1" <<'PY'
import json, os, sys
config_path, plugin_root, key = sys.argv[1:4]
with open(config_path, encoding="utf-8") as handle:
    cfg = json.load(handle)
cur = cfg
for part in key.split('.'):
    cur = cur[part]
if key in {'workdir', 'input', 'cookie_file', 'claude.auth_env_file'} and isinstance(cur, str) and cur and not os.path.isabs(os.path.expanduser(cur)):
    cur = os.path.abspath(os.path.join(plugin_root, cur))
print(cur)
PY
}

json_get_default() {
  "$PYTHON" - "$CONFIG" "$PLUGIN_ROOT" "$1" "${2:-}" <<'PY'
import json, os, sys
config_path, plugin_root, key, default = sys.argv[1:5]
with open(config_path, encoding="utf-8") as handle:
    cfg = json.load(handle)
cur = cfg
try:
    for part in key.split('.'):
        cur = cur[part]
except Exception:
    cur = default
if key in {'workdir', 'input', 'cookie_file', 'claude.auth_env_file'} and isinstance(cur, str) and cur and not os.path.isabs(os.path.expanduser(cur)):
    cur = os.path.abspath(os.path.join(plugin_root, cur))
print(cur)
PY
}

write_json_file() {
  local target="$1"
  local payload="$2"
  "$PYTHON" - "$target" "$payload" <<'PY'
import json, sys
target, payload = sys.argv[1], sys.argv[2]
data = json.loads(payload)
with open(target, "w", encoding="utf-8") as handle:
    json.dump(data, handle, ensure_ascii=False, indent=2)
    handle.write("\n")
PY
}

today_compact() {
  date '+%Y%m%d'
}

timestamp_compact() {
  date '+%Y%m%d_%H%M%S'
}

timestamp_iso() {
  date '+%Y-%m-%dT%H:%M:%S%z'
}

ensure_runtime_dirs() {
  WORKDIR=$(json_get workdir)
  LOGDIR="${WORKDIR}/logs"
  STATEDIR="${WORKDIR}/state"
  mkdir -p "$LOGDIR" "$STATEDIR"
}
