#!/usr/bin/env python3
import json
import os
import shutil
import stat
import subprocess
import tempfile
from pathlib import Path

PLUGIN_ROOT = Path(__file__).resolve().parents[1]
CONFIG = PLUGIN_ROOT / "config" / "config.json"
ANALYZE = PLUGIN_ROOT / "scripts" / "x_daily_analyze.sh"
SEND = PLUGIN_ROOT / "scripts" / "x_daily_send.sh"


def run(command, env=None):
    return subprocess.run(
        command,
        cwd=PLUGIN_ROOT,
        env=env,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )


def main():
    original_config = CONFIG.read_text(encoding="utf-8") if CONFIG.exists() else None
    temp_root = Path(tempfile.mkdtemp(prefix="x-daily-html-test-"))
    fake_bin = temp_root / "bin"
    workdir = temp_root / "workdir"
    fake_bin.mkdir()
    (workdir / "logs").mkdir(parents=True)
    (workdir / "state").mkdir()

    today = subprocess.check_output(["date", "+%Y%m%d"], text=True).strip()
    prefix = "test_daily"
    (workdir / f"{prefix}_近1天汇总.md").write_text("# Digest\n\n- Alpha signal", encoding="utf-8")
    (workdir / f"{prefix}_raw.json").write_text('{"accounts": []}\n', encoding="utf-8")
    (workdir / "state" / "latest_collect.json").write_text(json.dumps({"date": today, "status": "success"}), encoding="utf-8")

    fake_claude = fake_bin / "claude"
    fake_claude.write_text("#!/bin/zsh\nprint -- '# Analysis'\nprint -- ''\nprint -- '## 1. 一句话总览'\nprint -- 'Alpha <beta> & signal'\n", encoding="utf-8")
    fake_claude.chmod(fake_claude.stat().st_mode | stat.S_IXUSR)

    fake_lark = fake_bin / "lark-cli"
    fake_lark.write_text("#!/bin/zsh\nprint -- \"$@\" >> \"$LARK_CALLS\"\n", encoding="utf-8")
    fake_lark.chmod(fake_lark.stat().st_mode | stat.S_IXUSR)

    test_config = {
        "workdir": str(workdir),
        "input": str(workdir / "handles.md"),
        "cookie_file": str(workdir / "x_cookie_header.txt"),
        "days": 1,
        "max_pages": 1,
        "sleep": 0,
        "retry_wait": 0,
        "prefix": prefix,
        "recipient": {"type": "user", "id": "ou_test"},
        "analysis": {"backend": "cli", "max_tokens": 16000, "effort": "high"},
        "claude": {"command": str(fake_claude), "model": "", "timeout_seconds": 60, "auth_env_file": ""},
        "schedule": {"collect": {"hour": 0, "minute": 0}, "send": {"hour": 10, "minute": 0}},
    }

    env = os.environ.copy()
    env["PATH"] = f"{fake_bin}:{env['PATH']}"
    env["LARK_CALLS"] = str(temp_root / "lark_calls.txt")

    try:
        CONFIG.write_text(json.dumps(test_config, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

        analyze = run([str(ANALYZE)], env=env)
        assert analyze.returncode == 0, analyze.stderr + analyze.stdout

        state = json.loads((workdir / "state" / "latest_analysis.json").read_text(encoding="utf-8"))
        html_path = Path(state["analysis_html_path"])
        latest_html_path = Path(state["analysis_html_latest_path"])
        assert html_path == workdir / f"{prefix}_analysis_{today}.html"
        assert latest_html_path == workdir / f"{prefix}_analysis_latest.html"
        assert html_path.is_file() and html_path.stat().st_size > 0
        assert latest_html_path.is_file() and latest_html_path.stat().st_size > 0
        html = html_path.read_text(encoding="utf-8")
        assert "<!doctype html>" in html.lower()
        assert "Alpha &lt;beta&gt; &amp; signal" in html

        send = run([str(SEND), "--dry-run"], env=env)
        assert send.returncode == 0, send.stderr + send.stdout
        send_state = json.loads((workdir / "state" / "latest_send.json").read_text(encoding="utf-8"))
        assert send_state["analysis_html_path"] == str(html_path)
        calls = Path(env["LARK_CALLS"]).read_text(encoding="utf-8")
        assert "--file" not in calls
        assert f"im +messages-send --as bot --user-id ou_test --text X Daily Digest {today}：https://example.invalid/lark-file-dry-run --dry-run" in calls
    finally:
        if original_config is None:
            CONFIG.unlink(missing_ok=True)
        else:
            CONFIG.write_text(original_config, encoding="utf-8")
        shutil.rmtree(temp_root)


if __name__ == "__main__":
    main()
