---
name: x-daily-digest
description: Use when maintaining the X/Twitter daily digest automation that collects posts, generates Claude analysis, and pushes results to Feishu/Lark.
---

# X Daily Digest

This plugin owns a self-contained daily X/Twitter digest automation.

## Files

- Plugin root: repository root.
- Config: `config/config.json` copied from `config/config.example.json`.
- Default account list: `examples/handles.md`, copied by `scripts/setup.sh` to `<workdir>/handles.md` on first run.
- Runtime workdir: configured by `workdir`, default `./workdir`.
- State: `<workdir>/state/latest_collect.json`, `<workdir>/state/latest_analysis.json`, `<workdir>/state/latest_send.json`.
- Logs: `<workdir>/logs/`.

## Commands

Run from the plugin root:

```bash
scripts/setup.sh
scripts/verify_config.py
scripts/x_daily_collect.sh
scripts/x_daily_analyze.sh
scripts/x_daily_send.sh --dry-run
scripts/x_daily_send.sh
scripts/x_daily_run_once.sh --dry-run
scripts/x_daily_run_once.sh
scripts/install-launchd.sh
scripts/uninstall-launchd.sh
```

## Configuration

Edit `config/config.json`:

- `workdir`: output, state, and log directory.
- `input`: Markdown/text file containing X handles.
- `cookie_file`: file containing the X cookie header; never print its contents.
- `days`, `max_pages`, `sleep`, `retry_wait`, `prefix`: collection controls.
- `recipient.type`: `none` for local-only reports, `user` or `chat` for optional Feishu/Lark bot delivery.
- `recipient.id`: empty for `none`; Feishu/Lark `ou_...` user ID or `oc_...` chat ID when delivery is enabled.
- `analysis.backend`: `cli` by default; `api` is optional for advanced users.
- `analysis.max_tokens`, `analysis.effort`: API backend output/depth controls; CLI backend ignores these.
- `claude.command`: Claude Code CLI path for `analysis.backend = cli`.
- `claude.model`: Claude model ID; default to `claude-opus-4-8`.
- `claude.auth_env_file`: optional env file used only when `analysis.backend = "api"`.
- `schedule.collect`: local launchd time. The scheduler runs collect -> analyze -> send in one job.

## Daily Flow

`x_daily_collect.sh`:

1. Reads `config/config.json`.
2. Ensures `workdir`, `logs`, and `state` directories exist.
3. Runs the bundled collector at `scripts/x_recent_posts_collect.py`.
4. Produces current Markdown and raw JSON outputs in the workdir.
5. Writes `<workdir>/state/latest_collect.json` with status and paths.

`x_daily_analyze.sh`:

1. Verifies the digest Markdown and raw JSON are present.
2. Calls the configured analysis backend: Claude Code CLI by default, optional Anthropic API if `analysis.backend = api`.
3. Uses `prompts/daily_analysis_prompt.md`.
4. Writes `<workdir>/<prefix>_analysis_YYYYMMDD.md`, `<workdir>/<prefix>_analysis_latest.md`, and HTML equivalents.
5. Writes `<workdir>/state/latest_analysis.json`.

`x_daily_send.sh`:

1. Verifies today's collection state is successful.
2. Runs analysis.
3. Verifies today's analysis state is successful.
4. If `recipient.type = "none"`, skips delivery and leaves local HTML/Markdown reports in the workdir.
5. If delivery is enabled, uploads the latest HTML report to Feishu/Lark Drive and sends the link.
6. On any failure, sends only a text alert when delivery is enabled and never sends stale or partial files.

## Feishu/Lark Delivery

Feishu/Lark is optional. With `recipient.type = "none"`, `x_daily_send.sh` performs local-only output and does not require `lark-cli`.

To enable bot delivery, set `recipient.type` to `user` or `chat`. `x_daily_send.sh` uploads HTML with `lark-cli drive +upload --as user`, then sends the link with `lark-cli im +messages-send --as bot`.

- `recipient.type = "user"` sends with `lark-cli im +messages-send --as bot --user-id <id>`.
- `recipient.type = "chat"` sends with `lark-cli im +messages-send --as bot --chat-id <id>`.
- The bot must be authorized to send messages to the target user or group; for group sends, the bot must be added to the chat.
- `lark-cli` must be configured for both user Drive upload and bot message sending.
- Use `scripts/x_daily_send.sh --dry-run` after changing config.

## launchd

`install-launchd.sh` installs:

- `io.github.x-twitter-daily-digest.collect`

`uninstall-launchd.sh` removes that job and its plist. It leaves data, logs, and config untouched.

## Diagnostics

- Check `state/latest_collect.json`, `state/latest_analysis.json`, and `state/latest_send.json` first.
- Then inspect the `log_path` recorded in the failing state file.
- Check `launchd_collect.err.log` for scheduler-level errors.
- If collection fails, verify `input`, `cookie_file`, and X rate-limit status.
- If analysis fails, verify `analysis.backend`, Claude CLI login/command path, model access, and that digest/raw files are non-empty. For API backend, also verify `claude.auth_env_file` and Anthropic credentials.
- If sending fails, run `lark-cli doctor` and verify bot/user permissions.

## Safety

- Do not print X cookie contents.
- Do not send digest or analysis if today's collect/analysis state is missing or failed.
- Do not silently reuse previous successful outputs.
- Prefer `--dry-run` before real sends after any config or script change.
