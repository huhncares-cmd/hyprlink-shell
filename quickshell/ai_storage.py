"""Quickshell AI storage shim delegating directly to `hyprlink_desktop.ai_storage`.

Guarantees that Quickshell helpers (e.g. voice-input.py) can never reintroduce legacy
permissive AI defaults or insecure memory file permissions.
"""

from __future__ import annotations

import hyprlink_package

hyprlink_package.ensure()
from hyprlink_desktop import ai_storage as _impl  # noqa: E402
from hyprlink_desktop.ai_storage import *  # noqa: F401, F403, E402

__all__ = [name for name in dir(_impl) if not name.startswith("_")]
