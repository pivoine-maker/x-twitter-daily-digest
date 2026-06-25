#!/bin/zsh
set -euo pipefail

source "${0:A:h}/x_daily_lib.sh"

WORKDIR=$(json_get workdir)
PREFIX=$(json_get prefix)
DAYS=$(json_get days)
CLAUDE_COMMAND=$(json_get_default claude.command "claude")
CLAUDE_MODEL=$(json_get_default claude.model "claude-opus-4-8")
CLAUDE_TIMEOUT_SECONDS=$(json_get_default claude.timeout_seconds "3600")
CLAUDE_AUTH_ENV_FILE=$(json_get_default claude.auth_env_file "")
ANALYSIS_BACKEND=$(json_get_default analysis.backend "cli")
ANALYSIS_MAX_TOKENS=$(json_get_default analysis.max_tokens "16000")
ANALYSIS_EFFORT=$(json_get_default analysis.effort "high")
PROMPT_FILE="${PLUGIN_ROOT}/prompts/daily_analysis_prompt.md"
API_ANALYZER="${PLUGIN_ROOT}/scripts/x_daily_analyze_api.py"
LOGDIR="${WORKDIR}/logs"
STATEDIR="${WORKDIR}/state"
mkdir -p "$LOGDIR" "$STATEDIR"

STAMP=$(timestamp_compact)
TODAY=$(today_compact)
STARTED_AT=$(timestamp_iso)
LOG="${LOGDIR}/x_daily_analyze_${STAMP}.log"
DIGEST_MD="${WORKDIR}/${PREFIX}_近${DAYS}天汇总.md"
RAW_JSON="${WORKDIR}/${PREFIX}_raw.json"
ANALYSIS_MD="${WORKDIR}/${PREFIX}_analysis_${TODAY}.md"
ANALYSIS_LATEST="${WORKDIR}/${PREFIX}_analysis_latest.md"
ANALYSIS_HTML="${WORKDIR}/${PREFIX}_analysis_${TODAY}.html"
ANALYSIS_HTML_LATEST="${WORKDIR}/${PREFIX}_analysis_latest.html"

write_state() {
  local state_status="$1"
  local error_msg="${2:-}"
  local finished_at
  finished_at=$(timestamp_iso)
  write_json_file "$STATEDIR/latest_analysis.json" "$(cat <<JSON
{
  "date": "$TODAY",
  "started_at": "$STARTED_AT",
  "finished_at": "$finished_at",
  "status": "$state_status",
  "digest_md_path": "$DIGEST_MD",
  "raw_json_path": "$RAW_JSON",
  "analysis_md_path": "$ANALYSIS_MD",
  "analysis_latest_path": "$ANALYSIS_LATEST",
  "analysis_html_path": "$ANALYSIS_HTML",
  "analysis_html_latest_path": "$ANALYSIS_HTML_LATEST",
  "log_path": "$LOG",
  "error": "$error_msg"
}
JSON
)"
}

load_claude_auth_env() {
  if [[ -z "$CLAUDE_AUTH_ENV_FILE" ]]; then
    return 0
  fi
  if [[ ! -f "$CLAUDE_AUTH_ENV_FILE" ]]; then
    if [[ -n "${ANTHROPIC_API_KEY:-}" || -n "${ANTHROPIC_AUTH_TOKEN:-}" ]]; then
      echo "warning: Claude auth env file missing; using existing Anthropic credential from environment: $CLAUDE_AUTH_ENV_FILE"
      return 0
    fi
    echo "missing Claude auth env file: $CLAUDE_AUTH_ENV_FILE"
    return 1
  fi
  unset ANTHROPIC_AUTH_TOKEN ANTHROPIC_PROFILE ANTHROPIC_BASE_URL
  set -a
  source "$CLAUDE_AUTH_ENV_FILE"
  set +a
}

run_with_timeout() {
  if command -v gtimeout >/dev/null 2>&1; then
    gtimeout "$CLAUDE_TIMEOUT_SECONDS" "$@"
  elif command -v timeout >/dev/null 2>&1; then
    timeout "$CLAUDE_TIMEOUT_SECONDS" "$@"
  else
    "$@"
  fi
}

run_claude_cli() {
  local prompt
  prompt=$(cat <<EOF
$(cat "$PROMPT_FILE")

请读取并分析以下两个本地文件：

- Digest Markdown: $DIGEST_MD
- Raw JSON: $RAW_JSON

请把最终 Markdown 报告完整输出到标准输出。不要修改源文件。不要输出分析以外的解释文字。
EOF
)

  local args=("--add-dir" "$WORKDIR")
  if [[ -n "$CLAUDE_MODEL" ]]; then
    args+=("--model" "$CLAUDE_MODEL")
  fi
  args+=("-p")
  args+=("$prompt")

  run_with_timeout "$CLAUDE_COMMAND" "${args[@]}"
}

run_claude_api() {
  run_with_timeout "$PYTHON" "$API_ANALYZER" \
    --prompt-file "$PROMPT_FILE" \
    --digest "$DIGEST_MD" \
    --raw "$RAW_JSON" \
    --model "$CLAUDE_MODEL" \
    --max-tokens "$ANALYSIS_MAX_TOKENS" \
    --effort "$ANALYSIS_EFFORT" \
    --timeout-seconds "$CLAUDE_TIMEOUT_SECONDS"
}

run_analysis_backend() {
  if [[ "$ANALYSIS_BACKEND" == "api" ]]; then
    run_claude_api
  elif [[ "$ANALYSIS_BACKEND" == "cli" ]]; then
    run_claude_cli
  else
    echo "invalid analysis.backend: $ANALYSIS_BACKEND"
    return 1
  fi
}

render_html() {
  local markdown_path="$1"
  local html_path="$2"
  "$PYTHON" - "$markdown_path" "$html_path" "$TODAY" <<'PY'
import html
import re
import sys
from pathlib import Path

markdown_path = Path(sys.argv[1])
html_path = Path(sys.argv[2])
today = sys.argv[3]
source_name = markdown_path.name
text = markdown_path.read_text(encoding="utf-8")

sections = []
current = None
for line in text.splitlines():
    if line.startswith("## "):
        if current:
            sections.append(current)
        current = {"title": line[3:].strip(), "lines": []}
    elif current is not None:
        current["lines"].append(line)
if current:
    sections.append(current)

first_paragraph = ""
for line in text.splitlines():
    stripped = line.strip()
    if stripped and not stripped.startswith("#") and not stripped.startswith("---"):
        first_paragraph = stripped.lstrip("> ").strip()
        break

def inline(value):
    escaped = html.escape(value)
    escaped = re.sub(r"`([^`]+)`", r"<code>\1</code>", escaped)
    escaped = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", escaped)
    return escaped

def render_lines(lines):
    output = []
    list_items = []
    quote_lines = []

    def flush_list():
        if list_items:
            output.append("<ul>" + "".join(f"<li>{item}</li>" for item in list_items) + "</ul>")
            list_items.clear()

    def flush_quote():
        if quote_lines:
            output.append("<blockquote>" + "<br/>".join(quote_lines) + "</blockquote>")
            quote_lines.clear()

    for raw in lines:
        line = raw.rstrip()
        stripped = line.strip()
        if not stripped or stripped == "---":
            flush_list()
            flush_quote()
            continue
        if stripped.startswith(">"):
            flush_list()
            quote_lines.append(inline(stripped.lstrip("> ").strip()))
            continue
        flush_quote()
        if stripped.startswith("### "):
            flush_list()
            output.append(f"<h3>{inline(stripped[4:].strip())}</h3>")
        elif re.match(r"^\d+\.\s+", stripped):
            flush_list()
            output.append(f"<p class=\"rank\">{inline(stripped)}</p>")
        elif stripped.startswith("- "):
            list_items.append(inline(stripped[2:].strip()))
        else:
            flush_list()
            output.append(f"<p>{inline(stripped)}</p>")
    flush_list()
    flush_quote()
    return "\n".join(output)

cards = []
for index, section in enumerate(sections, 1):
    section_id = f"section-{index}"
    cards.append(f"""
      <section id=\"{section_id}\">
        <div class=\"section-head\"><h2>{inline(section['title'])}</h2></div>
        <div class=\"section-body\">{render_lines(section['lines'])}</div>
      </section>""")

toc = "\n".join(f"<a href=\"#section-{i}\">{inline(section['title'])}</a>" for i, section in enumerate(sections, 1))
title = f"{today[:4]}-{today[4:6]}-{today[6:]} X Daily Digest 分析"
subtitle = inline(first_paragraph or "每日 X/Twitter posts digest 中文分析报告")
body = "\n".join(cards)

document = f"""<!doctype html>
<html lang=\"zh-CN\">
<head>
  <meta charset=\"utf-8\" />
  <meta name=\"viewport\" content=\"width=device-width, initial-scale=1\" />
  <title>{html.escape(title)}</title>
  <style>
    :root {{ --bg:#f5f7fb; --panel:#fff; --text:#14213d; --muted:#64748b; --line:#e2e8f0; --blue:#2563eb; --purple:#7c3aed; --shadow:0 18px 60px rgba(15,23,42,.10); }}
    * {{ box-sizing: border-box; }}
    body {{ margin:0; background:radial-gradient(circle at top left, rgba(37,99,235,.16), transparent 34rem), radial-gradient(circle at top right, rgba(124,58,237,.12), transparent 32rem), var(--bg); color:var(--text); font-family:-apple-system,BlinkMacSystemFont,"Segoe UI","PingFang SC","Microsoft YaHei",Arial,sans-serif; line-height:1.72; }}
    .page {{ max-width:1120px; margin:0 auto; padding:32px 22px 72px; }}
    .hero, section, .toc {{ border:1px solid rgba(226,232,240,.9); background:rgba(255,255,255,.92); box-shadow:var(--shadow); }}
    .hero {{ padding:34px; border-radius:28px; background:linear-gradient(135deg, rgba(255,255,255,.96), rgba(239,246,255,.92)); }}
    .eyebrow {{ display:inline-flex; padding:6px 12px; border-radius:999px; background:rgba(37,99,235,.10); color:var(--blue); font-size:13px; font-weight:700; }}
    h1 {{ margin:18px 0 10px; max-width:860px; font-size:clamp(32px,5vw,56px); line-height:1.08; letter-spacing:-.04em; }}
    .subtitle {{ max-width:920px; margin:0; color:#334155; font-size:18px; }}
    .hero-meta {{ display:flex; flex-wrap:wrap; gap:10px; margin-top:24px; }}
    .pill {{ padding:8px 12px; border:1px solid var(--line); border-radius:999px; background:rgba(255,255,255,.72); color:#334155; font-size:13px; font-weight:650; }}
    .toc {{ position:sticky; top:0; z-index:5; display:flex; flex-wrap:wrap; gap:8px; margin:18px 0; padding:14px; border-radius:20px; backdrop-filter:blur(18px); }}
    .toc a {{ color:var(--blue); text-decoration:none; padding:7px 10px; border-radius:999px; background:#eff6ff; font-size:13px; font-weight:650; }}
    section {{ margin-top:18px; padding:28px; border-radius:24px; }}
    .section-head {{ display:flex; justify-content:space-between; gap:16px; align-items:center; margin-bottom:14px; }}
    h2 {{ margin:0; font-size:24px; letter-spacing:-.02em; }}
    h3 {{ margin:18px 0 8px; font-size:18px; color:#1e3a8a; }}
    p {{ margin:10px 0; }}
    ul {{ margin:10px 0 10px 1.2rem; padding:0; }}
    li {{ margin:7px 0; }}
    blockquote {{ margin:14px 0; padding:14px 16px; border-left:4px solid var(--blue); border-radius:14px; background:#eff6ff; color:#1e3a8a; }}
    code {{ padding:2px 6px; border-radius:7px; background:#f1f5f9; color:#0f172a; font-family:ui-monospace,SFMono-Regular,Menlo,Monaco,Consolas,monospace; }}
    .rank {{ padding:14px 16px; border:1px solid var(--line); border-radius:16px; background:#f8fafc; }}
    @media (max-width:720px) {{ .page {{ padding:18px 12px 44px; }} .hero, section {{ padding:20px; border-radius:22px; }} .toc {{ position:static; }} }}
    @media print {{ body {{ background:#fff; }} .toc {{ display:none; }} .hero, section {{ box-shadow:none; break-inside:avoid; }} }}
  </style>
</head>
<body>
  <main class=\"page\">
    <header class=\"hero\">
      <div class=\"eyebrow\">X / Twitter Daily Intelligence</div>
      <h1>{html.escape(title)}</h1>
      <p class=\"subtitle\">{subtitle}</p>
      <div class=\"hero-meta\">
        <span class=\"pill\">来源：{html.escape(source_name)}</span>
        <span class=\"pill\">形态：可上传飞书云空间的单文件 HTML</span>
      </div>
    </header>
    <nav class=\"toc\" aria-label=\"页面导航\">{toc}</nav>
{body}
  </main>
</body>
</html>
"""

html_path.write_text(document, encoding="utf-8")
PY
}

{
  echo "[$(date '+%Y-%m-%d %H:%M:%S %z')] starting x daily digest analysis"
  echo "config=$CONFIG"
  echo "backend=$ANALYSIS_BACKEND model=$CLAUDE_MODEL workdir=$WORKDIR digest=$DIGEST_MD raw=$RAW_JSON output=$ANALYSIS_MD"

  if [[ "$ANALYSIS_BACKEND" == "api" ]] && ! load_claude_auth_env; then
    write_state failed "missing Claude auth env file"
    exit 1
  fi
  if [[ "$ANALYSIS_BACKEND" == "cli" && ! -x "$CLAUDE_COMMAND" && -z "$(command -v "$CLAUDE_COMMAND" 2>/dev/null || true)" ]]; then
    echo "missing claude command: $CLAUDE_COMMAND"
    write_state failed "missing claude command"
    exit 1
  fi
  if [[ "$ANALYSIS_BACKEND" == "api" && ! -s "$API_ANALYZER" ]]; then
    echo "missing api analyzer: $API_ANALYZER"
    write_state failed "missing api analyzer"
    exit 1
  fi
  if [[ ! -s "$PROMPT_FILE" ]]; then
    echo "missing prompt: $PROMPT_FILE"
    write_state failed "missing prompt"
    exit 1
  fi
  if [[ ! -s "$DIGEST_MD" ]]; then
    echo "missing digest markdown: $DIGEST_MD"
    write_state failed "missing digest markdown"
    exit 1
  fi
  if [[ ! -s "$RAW_JSON" ]]; then
    echo "missing raw json: $RAW_JSON"
    write_state failed "missing raw json"
    exit 1
  fi

  TMP_OUTPUT="${ANALYSIS_MD}.tmp"
  rm -f "$TMP_OUTPUT"
  if ! run_analysis_backend > "$TMP_OUTPUT"; then
    echo "analysis backend failed: $ANALYSIS_BACKEND"
    rm -f "$TMP_OUTPUT"
    write_state failed "analysis backend failed: $ANALYSIS_BACKEND"
    exit 1
  fi
  if [[ ! -s "$TMP_OUTPUT" ]]; then
    echo "claude analysis produced empty output"
    rm -f "$TMP_OUTPUT"
    write_state failed "claude analysis produced empty output"
    exit 1
  fi

  TMP_HTML="${ANALYSIS_HTML}.tmp"
  rm -f "$TMP_HTML"
  if ! render_html "$TMP_OUTPUT" "$TMP_HTML"; then
    echo "html rendering failed"
    rm -f "$TMP_OUTPUT" "$TMP_HTML"
    write_state failed "html rendering failed"
    exit 1
  fi
  if [[ ! -s "$TMP_HTML" ]]; then
    echo "html rendering produced empty output"
    rm -f "$TMP_OUTPUT" "$TMP_HTML"
    write_state failed "html rendering produced empty output"
    exit 1
  fi

  mv "$TMP_OUTPUT" "$ANALYSIS_MD"
  cp "$ANALYSIS_MD" "$ANALYSIS_LATEST"
  mv "$TMP_HTML" "$ANALYSIS_HTML"
  cp "$ANALYSIS_HTML" "$ANALYSIS_HTML_LATEST"
  write_state success ""
  echo "[$(date '+%Y-%m-%d %H:%M:%S %z')] finished x daily digest analysis"
} >> "$LOG" 2>&1
