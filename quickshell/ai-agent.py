#!/usr/bin/env python3
"""Quickshell AI sidebar backend shim delegating to `hyprlink_desktop.ai_agent`.

Ensures Quickshell, HyprLink Desktop GUI, and HyprLink Android share the exact same
hash-bound shell command confirmation gate, memory-write authorization, 0700/0600 memory
permissions, and conservative AI defaults.
"""

from __future__ import annotations

import json
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import hyprlink_package  # noqa: E402

hyprlink_package.ensure()
from hyprlink_desktop import ai_agent as _agent  # noqa: E402


def _dispatch() -> None:
    # Support passing config patches via HYPRLINK_PAYLOAD env / stdin (`--save-config -`)
    # so API keys never appear in /proc/<pid>/cmdline. Pop immediately so child processes never inherit it.
    env_payload = os.environ.pop("HYPRLINK_PAYLOAD", None)
    if len(sys.argv) >= 3 and sys.argv[1] == "--save-config" and sys.argv[2] == "-":
        raw = env_payload if env_payload is not None else sys.stdin.read()
        try:
            _, refetch = _agent.apply_config_update(json.loads(raw or "{}"))
            print(json.dumps(_agent.state_payload(models=True if refetch else None), ensure_ascii=False))
        except ValueError as exc:
            print(json.dumps({"ok": False, "error": str(exc)}, ensure_ascii=False))
        return
    _agent.main()


if __name__ == "__main__":
    _dispatch()
