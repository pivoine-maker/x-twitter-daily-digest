#!/usr/bin/env python3
"""Generate the daily X digest analysis through the Anthropic API."""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path

import anthropic


DEFAULT_MODEL = "claude-opus-4-8"


def read_text(path: Path, label: str) -> str:
    if not path.is_file() or path.stat().st_size == 0:
        raise SystemExit(f"missing or empty {label}: {path}")
    return path.read_text(encoding="utf-8")


def build_prompt(prompt_file: Path, digest_path: Path, raw_path: Path) -> str:
    instructions = read_text(prompt_file, "prompt file")
    digest = read_text(digest_path, "digest markdown")
    raw = read_text(raw_path, "raw json")
    return f"""{instructions}

请分析下面两个本地文件的完整内容。文件路径仅用于溯源；分析必须以这里提供的内容为准。

<DigestMarkdown path=\"{digest_path}\">
{digest}
</DigestMarkdown>

<RawJSON path=\"{raw_path}\">
{raw}
</RawJSON>

请把最终 Markdown 报告完整输出到标准输出。不要修改源文件。不要输出分析以外的解释文字。
"""


def text_from_response(response: anthropic.types.Message) -> str:
    parts: list[str] = []
    for block in response.content:
        if block.type == "text":
            parts.append(block.text)
    return "".join(parts).strip()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prompt-file", required=True, type=Path)
    parser.add_argument("--digest", required=True, type=Path)
    parser.add_argument("--raw", required=True, type=Path)
    parser.add_argument("--model", default=DEFAULT_MODEL)
    parser.add_argument("--max-tokens", default=16000, type=int)
    parser.add_argument("--effort", default="high", choices=("low", "medium", "high", "xhigh", "max"))
    parser.add_argument("--timeout-seconds", default=3600, type=float)
    args = parser.parse_args()

    if not os.environ.get("ANTHROPIC_API_KEY") and not os.environ.get("ANTHROPIC_AUTH_TOKEN"):
        print(
            "missing Anthropic API credential: set ANTHROPIC_API_KEY "
            "or ANTHROPIC_AUTH_TOKEN in the environment/env_file",
            file=sys.stderr,
        )
        return 2

    prompt = build_prompt(args.prompt_file, args.digest, args.raw)
    client = anthropic.Anthropic(timeout=args.timeout_seconds)

    try:
        with client.messages.stream(
            model=args.model,
            max_tokens=args.max_tokens,
            thinking={"type": "adaptive"},
            output_config={"effort": args.effort},
            messages=[{"role": "user", "content": prompt}],
        ) as stream:
            chunks: list[str] = []
            for text in stream.text_stream:
                chunks.append(text)
            response = stream.get_final_message()
    except anthropic.AuthenticationError as exc:
        print(f"Anthropic authentication failed: {exc.message}", file=sys.stderr)
        return 2
    except anthropic.PermissionDeniedError as exc:
        print(f"Anthropic permission denied: {exc.message}", file=sys.stderr)
        return 2
    except anthropic.RateLimitError as exc:
        retry_after = exc.response.headers.get("retry-after") if exc.response else None
        suffix = f" retry-after={retry_after}s" if retry_after else ""
        print(f"Anthropic rate limited.{suffix}", file=sys.stderr)
        return 3
    except anthropic.APIConnectionError as exc:
        print(f"Anthropic connection error: {exc}", file=sys.stderr)
        return 3
    except anthropic.APIStatusError as exc:
        print(f"Anthropic API error {exc.status_code}: {exc.message}", file=sys.stderr)
        return 3

    if response.stop_reason == "refusal":
        detail = response.stop_details.explanation if response.stop_details else ""
        print(f"Anthropic refusal stop_reason. {detail}".strip(), file=sys.stderr)
        return 4

    output = "".join(chunks).strip() or text_from_response(response)
    if not output:
        print("Anthropic response contained no text output", file=sys.stderr)
        return 4

    print(output)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
