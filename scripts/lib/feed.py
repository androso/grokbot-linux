#!/usr/bin/env python3
"""Parse Cursor Grok Bot update JSON and rebuild the linux-x64 .deb URL."""

from __future__ import annotations

import json
import re
import sys

URL_RE = re.compile(
    r"^(https://downloads\.cursor\.com/[^/]+/stable)/([0-9a-f]{40})/"
)


def parse_feed(payload: dict) -> dict[str, str]:
    # Plan: version = JSON `name` if non-empty else `version`.
    name = str(payload.get("name") or "").strip()
    fallback = str(payload.get("version") or "").strip()
    version = name or fallback
    url = str(payload.get("url") or "").strip()
    if not version:
        raise ValueError("missing version (name/version)")
    match = URL_RE.match(url)
    if not match:
        raise ValueError(f"unparseable url: {url}")
    download_base = match.group(1)
    build_id = match.group(2)
    deb_url = f"{download_base}/{build_id}/linux/x64/Grok_Bot_{version}.deb"
    return {
        "version": version,
        "build_id": build_id,
        "download_base": download_base,
        "deb_url": deb_url,
    }


def main() -> int:
    raw = sys.stdin.read()
    try:
        payload = json.loads(raw)
    except json.JSONDecodeError:
        print("error: invalid JSON", file=sys.stderr)
        return 1
    if not isinstance(payload, dict):
        print("error: JSON object required", file=sys.stderr)
        return 1
    try:
        result = parse_feed(payload)
    except ValueError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1
    for key, value in result.items():
        print(f"{key}={value}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
