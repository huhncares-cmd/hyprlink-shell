#!/usr/bin/env python3
"""Quickshell AI sidebar backend shim delegating to `hyprlink_desktop.ai_agent`.

Ensures Quickshell, HyprLink Desktop GUI, and HyprLink Android share the exact same
hash-bound shell command confirmation gate, memory-write authorization, 0700/0600 memory
permissions, and conservative AI defaults.
"""

from __future__ import annotations

import sys
from pathlib import Path

try:
    from hyprlink_desktop.ai_agent import main
except ImportError:
    _dev_repo = Path.home() / "projects" / "hyprlink-desktop"
    if _dev_repo.is_dir():
        sys.path.insert(0, str(_dev_repo))
    from hyprlink_desktop.ai_agent import main

if __name__ == "__main__":
    main()
