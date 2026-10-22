#!/usr/bin/env python3
"""PRs from agent text, Slack links from user messages."""

from __future__ import annotations

import json
import os
import re
import sys
from pathlib import Path

RESET = "\033[0m"
PR_COLOR = "\033[38;5;117m"
SLACK_COLOR = "\033[38;5;183m"

MAX_LINES = 5
SLACK_RE = re.compile(r"https://[A-Za-z0-9.-]+\.slack\.com/\S+")
PR_URL_RE = re.compile(r"https://github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/pull/\d+")


def visible_len(text: str) -> int:
    n = 0
    i = 0
    while i < len(text):
        if text[i] == "\033":
            if i + 1 < len(text) and text[i + 1] == "]":
                bel = text.find("\x07", i)
                if bel == -1:
                    break
                i = bel + 1
                continue
            end = text.find("m", i)
            if end == -1:
                break
            i = end + 1
            continue
        n += 1
        i += 1
    return n


def paint(color: str, text: str) -> str:
    return f"{color}{text}{RESET}"


def hyperlink(url: str, label: str, color: str) -> str:
    safe = url.replace("\x07", "").replace("\033", "")
    return f"\x1b]8;;{safe}\x07{paint(color, label)}\x1b]8;;\x07"


def clean_url(url: str) -> str:
    return url.rstrip(".,);\"'")


def chunk_text(update: dict) -> str:
    content = update.get("content")
    if isinstance(content, dict):
        meta = content.get("_meta") if isinstance(content.get("_meta"), dict) else {}
        display = meta.get("displayText")
        if isinstance(display, str) and display:
            return display
        text = content.get("text")
        return text if isinstance(text, str) else ""
    if isinstance(content, list):
        parts = []
        for block in content:
            if isinstance(block, dict) and isinstance(block.get("text"), str):
                parts.append(block["text"])
        return "\n".join(parts)
    return ""


def cache_file(session_id: str) -> Path:
    home = os.environ.get("GROK_HOME") or str(Path.home() / ".grok")
    directory = Path(home) / "statusline-cache"
    directory.mkdir(parents=True, exist_ok=True)
    safe = "".join(ch if ch.isalnum() or ch in "-_" else "_" for ch in session_id)[:80]
    return directory / f"{safe or 'nosession'}.json"


def cached_collect(data: dict) -> list[dict]:
    path = data.get("transcript_path")
    if not isinstance(path, str):
        return []
    session_id = str(data.get("session_id") or "nosession")
    store = cache_file(session_id)
    try:
        stat = Path(path).stat()
        stamp = [stat.st_mtime_ns, stat.st_size]
    except OSError:
        return collect(path)

    try:
        saved = json.loads(store.read_text())
    except (OSError, json.JSONDecodeError):
        saved = None
    if isinstance(saved, dict) and saved.get("stamp") == stamp and isinstance(saved.get("links"), list):
        return saved["links"]

    links = collect(path)
    try:
        store.write_text(json.dumps({"stamp": stamp, "links": links}))
    except OSError:
        pass
    return links


def collect(path: str | None) -> list[dict]:
    if not path:
        return []
    links: list[dict] = []
    seen: set[str] = set()
    slack_n = 0
    try:
        handle = open(path, encoding="utf-8", errors="replace")
    except OSError:
        return []
    with handle:
        for line in handle:
            line = line.strip()
            if not line or "sessionUpdate" not in line:
                continue
            try:
                obj = json.loads(line)
            except json.JSONDecodeError:
                continue
            params = obj.get("params") if isinstance(obj, dict) else None
            update = params.get("update") if isinstance(params, dict) else None
            if not isinstance(update, dict):
                continue
            kind = update.get("sessionUpdate")
            if kind not in {"agent_message_chunk", "user_message_chunk"}:
                continue
            text = chunk_text(update)
            if not text:
                continue
            if kind == "agent_message_chunk":
                for match in PR_URL_RE.findall(text):
                    url = clean_url(match)
                    if url in seen:
                        continue
                    seen.add(url)
                    number = url.rstrip("/").split("/")[-1]
                    links.append({"kind": "pr", "label": f"#{number}", "url": url})
            else:
                for match in SLACK_RE.findall(text):
                    url = clean_url(match)
                    if url in seen:
                        continue
                    seen.add(url)
                    slack_n += 1
                    links.append({"kind": "slack", "label": f"s{slack_n}", "url": url})
    return links


def wrap(parts: list[str], columns: int) -> list[str]:
    lines: list[str] = []
    current: list[str] = []
    used = 0
    sep = " "
    for part in parts:
        width = visible_len(part)
        extra = width + (len(sep) if current else 0)
        if current and used + extra > columns:
            lines.append(sep.join(current))
            if len(lines) >= MAX_LINES:
                return lines
            current = [part]
            used = width
            continue
        current.append(part)
        used += extra
    if current and len(lines) < MAX_LINES:
        lines.append(sep.join(current))
    return lines


def build(data: dict) -> list[str]:
    columns = int(os.environ.get("COLUMNS") or "80")
    columns = max(16, min(columns, 500))
    parts = []
    for item in cached_collect(data):
        color = SLACK_COLOR if item["kind"] == "slack" else PR_COLOR
        parts.append(hyperlink(item["url"], item["label"], color))
    return wrap(parts, columns)


def main() -> int:
    raw = sys.stdin.read()
    try:
        data = json.loads(raw) if raw.strip() else {}
    except json.JSONDecodeError:
        return 0
    if not isinstance(data, dict):
        return 0
    try:
        lines = build(data)
    except Exception:
        return 0
    if lines:
        sys.stdout.write("\n".join(lines) + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())