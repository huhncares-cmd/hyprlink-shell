#!/usr/bin/env python3
"""Compatibility shim forwarding legacy mobile-bridge.py invocations to standalone `hyprlink`."""

from __future__ import annotations

import os
import shutil
import sys
from pathlib import Path


def main() -> None:
    target = shutil.which("hyprlink") or str(Path.home() / ".local" / "bin" / "hyprlink")
    if not os.path.exists(target):
        sys.stderr.write("hyprlink executable not found (install hyprlink-desktop)\n")
        raise SystemExit(127)
    os.execv(target, [target, *sys.argv[1:]])


if __name__ == "__main__":
    main()
