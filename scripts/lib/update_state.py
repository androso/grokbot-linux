#!/usr/bin/env python3
"""Load and save grokbot-update-manager state.json."""

from __future__ import annotations

import json
import os
import sys
import tempfile

DEFAULT: dict[str, object] = {
    "schema_version": 1,
    "status": "idle",
    "installed_version": "unknown",
    "installed_build_id": None,
    "candidate_version": None,
    "candidate_build_id": None,
    "candidate_deb_url": None,
    "package_path": None,
    "rollback_package_path": None,
    "error_message": None,
    "last_check_at": None,
    "last_successful_check_at": None,
    "auto_install_on_app_exit": True,
    "waiting_for_app_exit_auto_install": False,
    "rollback_blocked_version": None,
    "rollback_blocked_build_id": None,
}


def load(path: str) -> dict[str, object]:
    data = dict(DEFAULT)
    if not os.path.exists(path):
        return data
    with open(path, encoding="utf-8") as handle:
        raw = json.load(handle)
    if not isinstance(raw, dict):
        raise ValueError("state.json must be an object")
    data.update(raw)
    data["schema_version"] = 1
    return data


def save(path: str, data: dict[str, object]) -> None:
    parent = os.path.dirname(path) or "."
    os.makedirs(parent, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=".state-", dir=parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(data, handle, indent=2, sort_keys=True)
            handle.write("\n")
        os.chmod(tmp, 0o600)
        os.replace(tmp, path)
    except Exception:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def main() -> int:
    if len(sys.argv) < 3:
        print("usage: update_state.py dump|init|merge STATE_FILE", file=sys.stderr)
        return 2
    cmd = sys.argv[1]
    path = sys.argv[2]
    if cmd == "dump":
        json.dump(load(path), sys.stdout, indent=2, sort_keys=True)
        sys.stdout.write("\n")
        return 0
    if cmd == "init":
        if not os.path.exists(path):
            save(path, dict(DEFAULT))
        json.dump(load(path), sys.stdout, indent=2, sort_keys=True)
        sys.stdout.write("\n")
        return 0
    if cmd == "merge":
        patch = json.load(sys.stdin)
        if not isinstance(patch, dict):
            print("error: merge patch must be an object", file=sys.stderr)
            return 1
        data = load(path)
        data.update(patch)
        save(path, data)
        json.dump(data, sys.stdout, indent=2, sort_keys=True)
        sys.stdout.write("\n")
        return 0
    print(f"error: unknown command {cmd}", file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
