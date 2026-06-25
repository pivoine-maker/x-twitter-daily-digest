#!/usr/bin/env python3
"""Validate a local x-twitter-daily-digest config file without printing secrets."""

import json
import sys
from pathlib import Path

PLUGIN_ROOT = Path(__file__).resolve().parents[1]
CONFIG = PLUGIN_ROOT / "config" / "config.json"
REQUIRED_TOP_LEVEL = (
    "workdir",
    "input",
    "cookie_file",
    "days",
    "max_pages",
    "sleep",
    "retry_wait",
    "prefix",
    "recipient",
    "analysis",
    "claude",
    "schedule",
)


def fail(message):
    print(f"config error: {message}", file=sys.stderr)
    return 1


def resolve_path(value):
    path = Path(value).expanduser()
    if not path.is_absolute():
        path = PLUGIN_ROOT / path
    return path


def main():
    if not CONFIG.exists():
        return fail("config/config.json is missing; copy config/config.example.json first")

    try:
        config = json.loads(CONFIG.read_text(encoding="utf-8"))
    except Exception as exc:
        return fail(f"could not parse config/config.json: {exc}")

    for key in REQUIRED_TOP_LEVEL:
        if key not in config:
            return fail(f"missing required key: {key}")

    workdir = resolve_path(config["workdir"])
    input_path = resolve_path(config["input"])
    cookie_path = resolve_path(config["cookie_file"])
    auth_env = config.get("claude", {}).get("auth_env_file") or ""
    auth_env_path = resolve_path(auth_env) if auth_env else None

    recipient_type = config["recipient"].get("type")
    if recipient_type not in {"none", "user", "chat"}:
        return fail('recipient.type must be "none", "user", or "chat"')
    if recipient_type != "none" and (not config["recipient"].get("id") or config["recipient"].get("id") == "ou_xxx_or_oc_xxx"):
        return fail("recipient.id must be set to a real Feishu/Lark user ID or chat ID when recipient.type is not none")
    if config["analysis"].get("backend") not in {"api", "cli"}:
        return fail('analysis.backend must be "api" or "cli"')

    print("Config parsed successfully.")
    print(f"workdir: {workdir}")
    print(f"input: {input_path} ({'exists' if input_path.exists() else 'missing'})")
    print(f"cookie_file: {cookie_path} ({'exists' if cookie_path.exists() else 'missing'})")
    print(f"delivery: {recipient_type}")
    if auth_env_path:
        print(f"claude.auth_env_file: {auth_env_path} ({'exists' if auth_env_path.exists() else 'missing'})")
    print("No secret values were printed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
