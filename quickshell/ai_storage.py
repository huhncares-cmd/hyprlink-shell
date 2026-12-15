"""Quickshell AI storage shim delegating directly to `hyprlink_desktop.ai_storage`.

Guarantees that Quickshell helpers (e.g. voice-input.py) can never reintroduce legacy
permissive AI defaults or insecure memory file permissions.
"""

from __future__ import annotations

import os
import sys
from pathlib import Path

try:
    from hyprlink_desktop import ai_storage as _impl
except ImportError:
    _dev_env = os.environ.get("HYPRLINK_DEV_PATH", "").strip()
    if _dev_env and Path(_dev_env).is_dir():
        sys.path.insert(0, _dev_env)
        from hyprlink_desktop import ai_storage as _impl
    else:
        raise

from hyprlink_desktop.ai_storage import *  # noqa: F401, F403, E402

__all__ = [name for name in dir(_impl) if not name.startswith("_")]
