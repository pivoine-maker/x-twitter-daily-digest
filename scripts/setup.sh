#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="${0:A:h}"
PLUGIN_ROOT="${SCRIPT_DIR:h}"
CONFIG_DIR="${PLUGIN_ROOT}/config"
WORKDIR="${PLUGIN_ROOT}/workdir"

mkdir -p "$WORKDIR/logs" "$WORKDIR/state"

if [[ ! -f "${CONFIG_DIR}/config.json" ]]; then
  cp "${CONFIG_DIR}/config.example.json" "${CONFIG_DIR}/config.json"
  echo "Created config/config.json from config.example.json"
else
  echo "config/config.json already exists; leaving it unchanged"
fi

if [[ ! -f "${WORKDIR}/handles.md" ]]; then
  cp "${PLUGIN_ROOT}/examples/handles.md" "${WORKDIR}/handles.md"
  echo "Created workdir/handles.md from examples/handles.md"
else
  echo "workdir/handles.md already exists; leaving it unchanged"
fi

if [[ ! -f "${WORKDIR}/x_cookie_header.txt" ]]; then
  cat > "${WORKDIR}/x_cookie_header.txt" <<'EOF'
# Replace this file with your X.com Cookie request header value.
# See README.md for how to get it from your browser developer tools.
EOF
  chmod 600 "${WORKDIR}/x_cookie_header.txt"
  echo "Created workdir/x_cookie_header.txt placeholder"
else
  echo "workdir/x_cookie_header.txt already exists; leaving it unchanged"
fi

echo ""
echo "Next steps:"
echo "1. Log in to Claude Code CLI: claude /login"
echo "2. Edit config/config.json"
echo "3. Put your X cookie header in workdir/x_cookie_header.txt"
echo "4. Review or edit the default accounts in workdir/handles.md"
echo "5. Run: scripts/x_daily_run_once.sh --dry-run"
echo "6. Optional: set recipient.type to user/chat and configure lark-cli for Feishu/Lark bot delivery"
