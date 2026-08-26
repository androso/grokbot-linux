#!/usr/bin/env python3
"""CDP client for an isolated grok-bot-linux instance."""
from __future__ import annotations

import argparse
import base64
import json
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

try:
    import websocket
except ImportError:
    sys.stderr.write("error: python3 module websocket-client is missing (import websocket)\n")
    sys.exit(2)


def http_json(url: str, timeout: float = 3.0):
    with urllib.request.urlopen(url, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def page_target(port: int, timeout: float = 30.0) -> dict:
    deadline = time.time() + timeout
    last = "no response"
    while time.time() < deadline:
        try:
            targets = http_json(f"http://127.0.0.1:{port}/json/list")
        except Exception as exc:
            last = str(exc)
            time.sleep(0.2)
            continue
        pages = [t for t in targets if t.get("type") == "page" and t.get("webSocketDebuggerUrl")]
        if pages:
            return pages[0]
        last = f"{len(targets)} targets, none page"
        time.sleep(0.2)
    raise SystemExit(f"error: no CDP page target ({last})")


class Cdp:
    def __init__(self, port: int, timeout: float = 20.0):
        self.port = port
        target = page_target(port)
        self.ws = websocket.create_connection(target["webSocketDebuggerUrl"], timeout=timeout)
        self._id = 0
        self.timeout = timeout

    def close(self):
        try:
            self.ws.close()
        except Exception:
            pass

    def call(self, method: str, params=None, timeout=None):
        self._id += 1
        msg_id = self._id
        payload = {"id": msg_id, "method": method}
        if params:
            payload["params"] = params
        self.ws.send(json.dumps(payload))
        deadline = time.time() + (timeout or self.timeout)
        while time.time() < deadline:
            raw = self.ws.recv()
            data = json.loads(raw)
            if data.get("id") == msg_id:
                if "error" in data:
                    raise RuntimeError(f"{method}: {data['error']}")
                return data.get("result") or {}
        raise TimeoutError(method)

    def eval_js(self, expression: str):
        result = self.call(
            "Runtime.evaluate",
            {"expression": expression, "returnByValue": True, "awaitPromise": True},
        )
        inner = result.get("result") or {}
        if inner.get("subtype") == "error" or result.get("exceptionDetails"):
            raise RuntimeError(inner.get("description") or result.get("exceptionDetails"))
        return inner.get("value")


def dump_ax(nodes: list) -> str:
    interesting = {
        "RootWebArea",
        "main",
        "heading",
        "button",
        "link",
        "textbox",
        "searchbox",
        "dialog",
        "status",
        "paragraph",
        "StaticText",
    }
    lines = []
    for node in nodes:
        role = (node.get("role") or {}).get("value") or ""
        name = (node.get("name") or {}).get("value") or ""
        if role not in interesting:
            continue
        if role in {"none", "generic", "InlineTextBox"}:
            continue
        if not name and role in {"paragraph", "StaticText", "generic"}:
            continue
        lines.append(f"{role}\t{name}")
    return "\n".join(lines) + ("\n" if lines else "")


CLICK_JS = r"""
(() => {
  const want = %s;
  const norm = (s) => (s || "").replace(/\s+/g, " ").trim();
  const target = norm(want);
  const nodes = [...document.querySelectorAll('button, [role="button"], a')];
  for (const el of nodes) {
    const label = norm(el.getAttribute("aria-label") || el.innerText);
    if (label === target || label.startsWith(target)) {
      el.click();
      return {ok: true, label};
    }
  }
  return {ok: false, reason: "no match", want: target};
})()
"""

INFO_JS = r"""
(() => {
  const root = document.querySelector("[data-step]");
  return {
    title: document.title,
    url: location.href,
    step: root ? root.getAttribute("data-step") : null,
    platform: root ? root.getAttribute("data-platform") : null,
    theme: document.documentElement.getAttribute("data-theme"),
    text: (document.body && document.body.innerText || "").slice(0, 4000),
  };
})()
"""


def cmd_info(cdp: Cdp) -> dict:
    cdp.call("Runtime.enable")
    return cdp.eval_js(INFO_JS)


def cmd_snapshot(cdp: Cdp) -> str:
    cdp.call("Accessibility.enable")
    tree = cdp.call("Accessibility.getFullAXTree")
    info = cmd_info(cdp)
    header = [
        f"title: {info.get('title')}",
        f"url: {info.get('url')}",
        f"step: {info.get('step')}",
        f"platform: {info.get('platform')}",
        f"theme: {info.get('theme')}",
        "---",
    ]
    return "\n".join(header) + "\n" + dump_ax(tree.get("nodes") or [])


def cmd_screenshot(cdp: Cdp, path: Path):
    cdp.call("Page.enable")
    data = cdp.call("Page.captureScreenshot", {"format": "png"})
    blob = data.get("data")
    if not blob:
        raise SystemExit("error: screenshot returned no data")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(base64.b64decode(blob))


def cmd_click(cdp: Cdp, name: str) -> dict:
    cdp.call("Runtime.enable")
    result = cdp.eval_js(CLICK_JS % json.dumps(name))
    if not result or not result.get("ok"):
        raise SystemExit(f"error: click failed: {result}")
    return result


def cmd_wait_text(cdp: Cdp, needle: str, timeout: float):
    cdp.call("Runtime.enable")
    deadline = time.time() + timeout
    last = ""
    while time.time() < deadline:
        last = cdp.eval_js("(document.body && document.body.innerText) || ''") or ""
        if needle in last:
            return
        time.sleep(0.25)
    raise SystemExit(f"error: timed out waiting for {needle!r}")


READY_JS = r"""
(() => {
  const title = document.title || "";
  const text = (document.body && document.body.innerText || "").trim();
  return title === "Grok Bot" && text.length > 10;
})()
"""


def cmd_wait_ready(cdp: Cdp, timeout: float):
    cdp.call("Runtime.enable")
    deadline = time.time() + timeout
    while time.time() < deadline:
        if cdp.eval_js(READY_JS):
            return
        time.sleep(0.25)
    raise SystemExit("error: timed out waiting for Grok Bot UI")


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog="cdp.py")
    parser.add_argument("--port", type=int, required=True)
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("info")
    p_snap = sub.add_parser("snapshot")
    p_snap.add_argument("--path")
    p_shot = sub.add_parser("screenshot")
    p_shot.add_argument("--path", required=True)
    p_click = sub.add_parser("click")
    p_click.add_argument("--role", default="button")
    p_click.add_argument("--name", required=True)
    p_wait = sub.add_parser("wait-text")
    p_wait.add_argument("--text", required=True)
    p_wait.add_argument("--timeout", type=float, default=30)
    p_ready = sub.add_parser("wait-ready")
    p_ready.add_argument("--timeout", type=float, default=30)
    p_eval = sub.add_parser("eval")
    p_eval.add_argument("--js", required=True)

    args = parser.parse_args(argv)
    cdp = Cdp(args.port)
    try:
        if args.cmd == "info":
            json.dump(cmd_info(cdp), sys.stdout, indent=2)
            sys.stdout.write("\n")
        elif args.cmd == "snapshot":
            text = cmd_snapshot(cdp)
            if args.path:
                path = Path(args.path)
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(text, encoding="utf-8")
            else:
                sys.stdout.write(text)
        elif args.cmd == "screenshot":
            cmd_screenshot(cdp, Path(args.path))
        elif args.cmd == "click":
            json.dump(cmd_click(cdp, args.name), sys.stdout, indent=2)
            sys.stdout.write("\n")
        elif args.cmd == "wait-text":
            cmd_wait_text(cdp, args.text, args.timeout)
        elif args.cmd == "wait-ready":
            cmd_wait_ready(cdp, args.timeout)
        elif args.cmd == "eval":
            json.dump(cdp.eval_js(args.js), sys.stdout, indent=2, default=str)
            sys.stdout.write("\n")
        else:
            return 2
    finally:
        cdp.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
