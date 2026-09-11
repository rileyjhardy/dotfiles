#!/usr/bin/env python3
"""Publish usage from live Codex rollouts to Herdr; invoked by tab_bar_right."""
import json
import os
from pathlib import Path
import subprocess


def reverse_lines(path):
    """Read newest records first without loading a whole conversation."""
    with path.open("rb") as stream:
        position = stream.seek(0, 2)
        pending = b""
        while position:
            size = min(position, 65536)
            position -= size
            stream.seek(position)
            lines = (stream.read(size) + pending).split(b"\n")
            pending = lines[0]
            yield from reversed(lines[1:])
        if pending:
            yield pending


def read_usage(path):
    info = limits = None
    stamp = ""
    for line in reverse_lines(path):
        if b'"token_count"' not in line:
            continue
        try:
            event = json.loads(line)
        except (ValueError, UnicodeDecodeError):
            continue  # The final record may still be being written.
        payload = event.get("payload", {})
        if event.get("type") != "event_msg" or payload.get("type") != "token_count":
            continue
        if info is None:
            info = payload.get("info")
        rate = payload.get("rate_limits")
        if limits is None and rate and rate.get("limit_id") in (None, "codex"):
            limits = rate
            stamp = event.get("timestamp", "")
        if info is not None and limits is not None:
            break
    return info, limits, stamp


def limits_label(limits):
    labels = []
    for key in ("primary", "secondary"):
        window = (limits or {}).get(key) or {}
        used, minutes = window.get("used_percent"), window.get("window_minutes")
        if used is None or not minutes:
            continue
        if minutes % 1440 == 0:
            duration = f"{minutes // 1440}d"
        elif minutes % 60 == 0:
            duration = f"{minutes // 60}h"
        else:
            duration = f"{minutes}m"
        labels.append(f"{duration} {used:.0f}%")
    return " · ".join(labels)


def context_label(info):
    window = (info or {}).get("model_context_window")
    used = ((info or {}).get("last_token_usage") or {}).get("total_tokens")
    if not window or used is None:
        return ""
    # Cumulative usage counts the same context repeatedly across requests.
    return f"ctx {min(100, max(0, used / window * 100)):.0f}%"


def herdr(*args):
    return subprocess.run(["herdr", *args], capture_output=True, text=True,
                          timeout=2, check=True).stdout


def main():
    agents = json.loads(herdr("agent", "list"))["result"]["agents"]
    agents = [a for a in agents if a.get("agent") == "codex"
              and (a.get("agent_session") or {}).get("value")]
    if not agents:
        return
    root = Path(os.environ.get("CODEX_HOME", str(Path.home() / ".codex"))) / "sessions"
    paths = {}
    for path in root.rglob("*.jsonl"):
        paths[path.name[-42:-6]] = path  # UUID suffix; never match by cwd.
    readings = []
    for agent in agents:
        path = paths.get(agent["agent_session"]["value"])
        if path:
            try:
                readings.append((agent, *read_usage(path)))
            except OSError:
                continue
    # Rate limits are account-wide: only the tab_bar_right corner shows them,
    # not each agent's sidebar row (which would just repeat the same number).
    newest = max(readings, key=lambda r: r[3], default=None)
    label = limits_label(newest[2]) if newest else ""
    for agent, info, _, _ in readings:
        args = ["pane", "report-metadata", agent["pane_id"], "--source", "codex-usage",
                "--agent", "codex", "--ttl-ms", "90000"]
        ctx = context_label(info)
        args.extend(["--token", f"ctx={ctx}"] if ctx else ["--clear-token", "ctx"])
        try:
            herdr(*args)
        except (subprocess.SubprocessError, OSError):
            continue  # A pane may close during the poll.
    if label:
        print(f"codex {label}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.SubprocessError):
        pass  # A stopped server should leave the status entry empty.
