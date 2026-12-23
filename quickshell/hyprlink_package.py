"""Makes `import hyprlink_desktop` work for the Quickshell backends.

The package is importable directly when it is installed system-wide. In a virtual environment, with
pipx or from a checkout only the `hyprlink` command knows where it is, so that command is asked.
"""

from __future__ import annotations

import importlib.util
import os
import shutil
import subprocess
import sys
from pathlib import Path


def ensure() -> None:
    if importlib.util.find_spec("hyprlink_desktop"):
        return
    path = os.environ.get("HYPRLINK_DEV_PATH", "").strip()
    if not path:
        command = shutil.which("hyprlink") or str(Path.home() / ".local" / "bin" / "hyprlink")
        try:
            path = subprocess.run([command, "--module-path"], capture_output=True, text=True, timeout=5).stdout.strip()
        except (OSError, subprocess.SubprocessError):
            path = ""
    if path and (Path(path) / "hyprlink_desktop" / "__init__.py").is_file():
        sys.path.append(path)
        importlib.invalidate_caches()
    # Otherwise the import that follows fails and names the missing package.
