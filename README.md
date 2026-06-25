# X/Twitter Daily Digest for Claude

X/Twitter Daily Digest is a **daily scheduled intelligence digest** for the X accounts you care about most. It collects recent posts from your chosen first-hand sources, asks Claude to organize the signal, cross-check claims across accounts, surface disagreements or weak evidence, and produce a critical Chinese analysis report instead of a simple link dump.

The project is built for people who follow primary-source builders, researchers, labs, founders, journalists, and niche experts on X. Each daily run turns a noisy timeline into a structured brief: what happened, who said it, which claims are well-supported, where the evidence is thin, and what deserves follow-up. The result is rendered as Markdown + single-file HTML and can optionally be delivered to Feishu/Lark.

Highlights:

- **Daily scheduled monitoring**: install the macOS `launchd` job once and generate a fresh digest automatically every day.
- **First-hand source focus**: maintain a simple Markdown list of X handles so the collector tracks the accounts you actually trust or want to watch.
- **Evidence-oriented analysis**: the Claude prompt asks for source-aware summaries, critical viewpoints, evidence strength, and open questions.
- **Cross-account synthesis**: posts are grouped into a coherent report so related claims, product updates, and debates are easier to compare.
- **Local-first workflow**: raw JSON, Markdown, HTML, logs, and state stay under `workdir/` for auditability and debugging.
- **Optional delivery**: keep reports local by default, or upload the HTML and send a Feishu/Lark link when bot delivery is configured.

This repository is a self-contained Claude Code plugin-style automation project. It includes the X/Twitter collector, Claude analysis scripts, Feishu/Lark delivery scripts, and macOS `launchd` scheduling helpers.

## Demo

View the public HTML demo: https://pivoine-maker.github.io/x-twitter-daily-digest/

> **Important:** This project uses X.com's web GraphQL endpoints with your own browser cookie. X may change or rate-limit these endpoints at any time. Use responsibly, respect X's terms and rate limits, and do not share your cookie.

## What it does

1. Reads `@handles` from a Markdown/text file.
2. Collects each account's recent public posts from X/Twitter.
3. Writes a raw JSON file and a Markdown digest.
4. Sends the digest + raw JSON to Claude for a Chinese evidence-oriented analysis report.
5. Renders the report to Markdown and HTML.
6. Uploads the HTML to Feishu/Lark Drive and sends the link to a user or chat.

## Repository layout

- `.claude-plugin/plugin.json` — Claude Code plugin manifest.
- `config/config.example.json` — safe example config. Copy to `config/config.json` locally.
- `examples/handles.md` — default account list used to initialize `workdir/handles.md`.
- `prompts/daily_analysis_prompt.md` — Claude analysis instructions.
- `scripts/x_recent_posts_collect.py` — bundled X/Twitter recent-post collector.
- `scripts/x_daily_collect.sh` — run collection and write state.
- `scripts/x_daily_analyze_api.py` — optional Anthropic API analysis backend for advanced users.
- `scripts/x_daily_analyze.sh` — generate Markdown + HTML analysis.
- `scripts/x_daily_send.sh` — validate today's outputs, upload HTML, and send Feishu/Lark link.
- `scripts/x_daily_run_once.sh` — run collection, analysis, and send once.
- `scripts/install-launchd.sh` — install a macOS daily scheduled job.
- `scripts/uninstall-launchd.sh` — remove the scheduled job.
- `scripts/setup.sh` — create local config and workdir placeholders.
- `scripts/verify_config.py` — validate local config without printing secrets.
- `skills/x-daily-digest/SKILL.md` — Claude Code skill metadata/instructions.

## Requirements

- macOS or Linux shell environment. `launchd` scheduling is macOS-only.
- Python 3.10+.
- Python packages in `requirements.txt`:
  - `requests`
- Claude Code CLI installed and logged in.
- An authenticated X.com browser cookie for best collection results.
- Optional: `lark-cli` plus a Feishu/Lark bot if you want automatic delivery. Without Feishu/Lark, the tool still writes local Markdown/HTML reports.

Install Python dependencies:

```bash
python3 -m pip install -r requirements.txt
```

## Quick start

This project is meant to become a **daily scheduled digest job**. First run it manually to verify your X cookie, Claude CLI, and optional Feishu/Lark delivery; then install the scheduler so the digest runs automatically every day.

```bash
git clone https://github.com/pivoine-maker/x-twitter-daily-digest.git
cd x-twitter-daily-digest
python3 -m pip install -r requirements.txt
claude /login
scripts/setup.sh
```

`scripts/setup.sh` copies the bundled default account list from `examples/handles.md` to `workdir/handles.md`. Then edit the generated local files:

```text
config/config.json
workdir/handles.md        # prefilled from examples/handles.md; review/delete/add accounts as needed
workdir/x_cookie_header.txt
```

Validate config:

```bash
scripts/verify_config.py
```

Run a safe end-to-end dry run:

```bash
scripts/x_daily_run_once.sh --dry-run
```

Run for real after the dry run succeeds:

```bash
scripts/x_daily_run_once.sh
```

By default, `recipient.type` is `none`, so the real run only writes local Markdown/HTML reports under `workdir/` and does not require Feishu/Lark. Configure Feishu/Lark only if you want bot delivery.

After the manual run succeeds, enable the daily scheduled task on macOS:

```bash
scripts/install-launchd.sh
```

## Configuration

Copy the example config first:

```bash
cp config/config.example.json config/config.json
```

The default example uses paths relative to the repository root:

```json
{
  "workdir": "./workdir",
  "input": "./workdir/handles.md",
  "cookie_file": "./workdir/x_cookie_header.txt",
  "days": 1,
  "max_pages": 6,
  "sleep": 1.5,
  "retry_wait": 180,
  "prefix": "x_recent_posts_daily",
  "recipient": {
    "type": "none",
    "id": ""
  },
  "analysis": {
    "backend": "cli",
    "max_tokens": 16000,
    "effort": "high"
  },
  "claude": {
    "command": "claude",
    "model": "claude-opus-4-8",
    "timeout_seconds": 3600,
    "auth_env_file": ""
  },
  "schedule": {
    "collect": { "hour": 8, "minute": 17 },
    "send": { "hour": 8, "minute": 17 }
  }
}
```

Key fields:

- `workdir`: where runtime files, logs, state, and reports are written.
- `input`: Markdown/text file containing X handles such as `@OpenAI`.
- `cookie_file`: file containing your X.com `Cookie` request header value.
- `days`: lookback window.
- `max_pages`: max timeline pages fetched per account.
- `sleep`: delay between accounts.
- `retry_wait`: delay after rate-limit errors.
- `recipient.type`: `none` for local-only reports, `user` or `chat` for Feishu/Lark bot delivery.
- `recipient.id`: empty when `recipient.type = "none"`; Feishu/Lark `ou_...` user ID or `oc_...` chat ID when delivery is enabled.
- `analysis.backend`: `cli` by default. `api` is optional for advanced users.
- `claude.command`: Claude Code CLI command, usually `claude`.
- `claude.model`: Claude model ID used by the analyzer.
- `claude.auth_env_file`: optional env file used only when `analysis.backend = "api"`.
- `schedule.collect`: daily macOS `launchd` time for the scheduled task. The current scheduler runs collect → analyze → send as one job.
- `schedule.send`: reserved for compatibility with earlier config shapes; the current scheduled task uses `schedule.collect` as the single daily run time.

`config/config.json` and `workdir/` are intentionally ignored by Git.

## Add accounts

This repository includes a default account list in `examples/handles.md` covering AI labs, researchers, robotics, generative video, and related builders. `scripts/setup.sh` copies it to `workdir/handles.md` on first run.

Edit `workdir/handles.md` to remove accounts you do not care about or add your own:

```markdown
# Accounts to monitor

@OpenAI
@AnthropicAI
@claudeai
@sama
```

The collector extracts unique `@handles` from the file. Large lists are more likely to hit X rate limits, so reduce the list or increase `sleep` / `retry_wait` if collection is slow.

## How to get your X/Twitter cookie

The collector works much better with an authenticated X.com cookie. The cookie lets the script make the same kind of web requests your browser makes.

### Chrome / Edge

1. Open <https://x.com/> and make sure you are logged in.
2. Open Developer Tools: `Option + Command + I` on macOS, or `F12` / `Ctrl + Shift + I` on Windows/Linux.
3. Go to the **Network** tab.
4. Refresh the page.
5. Click a request to `x.com` or `api.x.com`, preferably a GraphQL request under `/i/api/graphql/...`.
6. In **Headers** → **Request Headers**, find the `Cookie` header.
7. Copy the entire cookie value after `Cookie:`.
8. Paste it into `workdir/x_cookie_header.txt` as one line.
9. Restrict permissions:

```bash
chmod 600 workdir/x_cookie_header.txt
```

### Safari

1. Enable **Develop** menu: Safari Settings → Advanced → Show features for web developers.
2. Open <https://x.com/> and log in.
3. Open Web Inspector → Network.
4. Refresh the page.
5. Select a request to `x.com` / `api.x.com`.
6. Copy the full `Cookie` request header value into `workdir/x_cookie_header.txt`.

### Cookie safety

- Treat this cookie like a password.
- Never commit it.
- Never paste it into issues, logs, screenshots, or chat.
- If leaked, log out of X sessions or rotate/revoke the session from X account settings.
- The scripts never intentionally print cookie contents.

You can force guest mode with an empty `cookie_file`, but guest mode is often more rate-limited and incomplete.

## Claude setup

Default backend is `analysis.backend = "cli"`, using your local Claude Code CLI login. No Anthropic API key is required.

Install Claude Code if needed, then log in:

```bash
claude /login
```

The analysis step runs roughly as:

```bash
claude --add-dir "$workdir" --model "$model" -p "$prompt"
```

Make sure the same shell or scheduled job environment can find the `claude` command. If `claude` is not on PATH, set an absolute path in `config/config.json`:

```json
"claude": {
  "command": "/absolute/path/to/claude",
  "model": "claude-opus-4-8",
  "timeout_seconds": 3600,
  "auth_env_file": ""
}
```

### Optional: Anthropic API backend

Advanced users can still use the API backend by setting `analysis.backend = "api"`, installing the SDK, and providing an env file:

```bash
python3 -m pip install anthropic
cat > workdir/anthropic.env <<'EOF'
ANTHROPIC_API_KEY=REPLACE_WITH_YOUR_ANTHROPIC_API_KEY
EOF
chmod 600 workdir/anthropic.env
```

Then set:

```json
"analysis": { "backend": "api" },
"claude": { "auth_env_file": "./workdir/anthropic.env" }
```

## Feishu/Lark setup optional

You do **not** need Feishu/Lark to use this project. The default config is:

```json
"recipient": {
  "type": "none",
  "id": ""
}
```

In this mode, `x_daily_run_once.sh` still runs collection and Claude analysis, then writes local Markdown/HTML reports under `workdir/`. It skips Drive upload and bot messaging.

If you want automatic Feishu/Lark delivery, set `recipient.type` to `user` or `chat` and configure `lark-cli`. Delivery uses two different identities:

- `lark-cli drive +upload --as user` uploads the HTML report to Drive as the authenticated user.
- `lark-cli im +messages-send --as bot` sends the final link message as your Feishu/Lark bot.

Before enabling real delivery, make sure all of the following are true:

1. You have created or selected a Feishu/Lark custom app / bot.
2. The bot has permission to send messages to the target user or chat.
3. If `recipient.type = "chat"`, the bot has been added to that group chat.
4. `lark-cli` is authenticated/configured for both user Drive upload and bot message sending.
5. `lark-cli doctor` or an equivalent check succeeds in your environment.
6. A dry run succeeds before you remove `--dry-run`.

Install and authenticate `lark-cli` according to its own documentation and your Feishu/Lark tenant's app approval process. Then set the delivery target in `config/config.json`:

```json
"recipient": {
  "type": "user",
  "id": "ou_xxx"
}
```

or:

```json
"recipient": {
  "type": "chat",
  "id": "oc_xxx"
}
```

A `user` recipient ID usually starts with `ou_...`; a group chat ID usually starts with `oc_...`. The bot must be allowed to message that target. If your tenant requires admin approval for bot scopes, finish that approval first.

Always run `scripts/x_daily_send.sh --dry-run` or `scripts/x_daily_run_once.sh --dry-run` before a real send.

## Manual commands

From the repo root:

```bash
scripts/x_daily_collect.sh
scripts/x_daily_analyze.sh
scripts/x_daily_send.sh --dry-run
scripts/x_daily_send.sh
scripts/x_daily_run_once.sh --dry-run
scripts/x_daily_run_once.sh
```

## Daily Scheduled Task with macOS launchd

Install a daily scheduled task:

```bash
scripts/install-launchd.sh
```

Remove it:

```bash
scripts/uninstall-launchd.sh
```

The installed job label is:

```text
io.github.x-twitter-daily-digest.collect
```

The scheduler runs `scripts/x_daily_run_once.sh`, so collection, analysis, and send happen in a single daily job.

## Runtime files

With the default config, runtime files are under `workdir/`:

- `state/latest_collect.json`
- `state/latest_analysis.json`
- `state/latest_send.json`
- `logs/*.log`
- `x_recent_posts_daily_近1天汇总.md`
- `x_recent_posts_daily_raw.json`
- `x_recent_posts_daily_analysis_YYYYMMDD.md`
- `x_recent_posts_daily_analysis_YYYYMMDD.html`
- `x_recent_posts_daily_analysis_latest.md`
- `x_recent_posts_daily_analysis_latest.html`

## Safety rules built into the flow

- Cookie contents are not printed.
- Send flow only sends when today's collection and analysis both succeeded.
- Failures send only a text alert and do not reuse old digest/analysis files.
- `--dry-run` avoids real Feishu/Lark sends and Drive uploads.
- Local config, runtime files, cookies, and env files are ignored by Git.

## Troubleshooting

### Collection is slow or incomplete

X can rate-limit heavily. Try:

- Reduce the number of accounts.
- Increase `sleep` and `retry_wait`.
- Lower `max_pages`.
- Use a fresh authenticated cookie.
- Run at a less busy time.

The raw JSON records per-account statuses, including `rate_limited` errors.

### Analysis fails

Check:

- `workdir/state/latest_analysis.json`
- the `log_path` in that state file
- whether `claude /login` has been completed
- whether `claude.command` is on PATH or set to an absolute path
- model access for `claude.model`
- if using `analysis.backend = "api"`, whether `anthropic` is installed and `claude.auth_env_file` exists

### Send fails

Check:

- `workdir/state/latest_send.json`
- the `log_path` in that state file
- `lark-cli doctor`
- bot permissions
- user/chat ID correctness

## Development checks

```bash
zsh -n scripts/*.sh
python3 -m py_compile scripts/*.py
python3 scripts/test_html_integration.py
```

## License

MIT. See [LICENSE](LICENSE).
