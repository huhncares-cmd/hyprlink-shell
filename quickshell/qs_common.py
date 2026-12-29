"""Shared paths and helpers for the Quickshell Python backends.

Secrets and persistent state live outside the dotfiles repository:
  DATA_DIR    ~/.local/share/quickshell-ai         (0700) configs, tokens, keys, chat sessions
  RUNTIME_DIR $XDG_RUNTIME_DIR/quickshell-ai        (0700) live state, caches, clipboard history
"""

from __future__ import annotations

import functools
import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import material

HOME = Path.home()
SCRIPT_DIR = Path(__file__).resolve().parent
DATA_DIR = HOME / ".local" / "share" / "quickshell-ai"
RUNTIME_DIR = Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}") / "quickshell-ai"

PALETTE_PATH = SCRIPT_DIR / "palette.json"
SETTINGS_PATH = Path(os.environ.get("XDG_CONFIG_HOME") or HOME / ".config") / "hyprlink-shell" / "settings.json"
LANGUAGES = ("en", "de")

# Colour the shell uses without a wallpaper theme.
DEFAULT_SEED = "#8686df"


def make_palette(seed: str = DEFAULT_SEED, mode: str = "default") -> dict[str, str]:
    """palette.json: Material roles for Quickshell and the HyprLink apps, plus the names other tools read."""
    roles = material.scheme(seed)
    return {
        "mode": mode,
        "seed": seed,
        **roles,
        # Read by the terminal page, Hyprland, hyprlock and HyprLink before 3.0
        "bgBase": roles["surface"],
        "bgSurface": roles["surfaceContainer"],
        "bgElevated": roles["surfaceContainerHigh"],
        "bgHover": roles["surfaceContainerHighest"],
        "bgActive": roles["secondaryContainer"],
        "borderSubtle": roles["outlineVariant"],
        "borderFocus": roles["outline"],
        "textPrimary": roles["onSurface"],
        "textSecondary": roles["onSurfaceVariant"],
        "textMuted": roles["outline"],
        "accent": roles["primary"],
        "accentSoft": roles["primaryContainer"],
        "accentCyan": roles["tertiary"],
        "danger": roles["error"],
    }


DEFAULT_PALETTE = make_palette()


def private_dir(path: Path) -> Path:
    path.mkdir(parents=True, exist_ok=True)
    try:
        os.chmod(path, 0o700)
    except OSError:
        pass
    return path


def data_path(name: str) -> Path:
    return private_dir(DATA_DIR) / name


def runtime_path(name: str) -> Path:
    return private_dir(RUNTIME_DIR) / name


def read_json(path: Path, default=None):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return default


def _atomic_write(path: Path, write_fn, mode: int) -> None:
    """Atomically writes a file using O_CREAT | O_EXCL | O_NOFOLLOW temp creation and os.replace."""
    import secrets
    import threading

    path.parent.mkdir(parents=True, exist_ok=True)
    flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0)
    tmp = path.with_name(f".{path.name}.{os.getpid()}.{threading.get_ident()}.{secrets.token_hex(4)}.tmp")
    fd = os.open(tmp, flags, mode)
    try:
        os.fchmod(fd, mode)
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            write_fn(fh)
        os.replace(tmp, path)
    except BaseException:
        try:
            tmp.unlink(missing_ok=True)
        except OSError:
            pass
        raise


# ---------------------------------------------------------------------------
# Language: the same texts and the same rules as I18n.qml and settings.js
# ---------------------------------------------------------------------------
def system_language() -> str:
    raw = next((v for name in ("LC_ALL", "LC_MESSAGES", "LANG") if (v := os.environ.get(name, ""))), "")
    wishes = [] if not raw or re.match(r"(C|POSIX)\b", raw) else os.environ.get("LANGUAGE", "").split(":")
    known = (re.split(r"[-_.@]", wish.strip())[0].lower() for wish in [*wishes, raw])
    return next((code for code in known if code in LANGUAGES), "en")


def language() -> str:
    settings = read_json(SETTINGS_PATH, {})
    chosen = settings.get("language") if isinstance(settings, dict) else None
    return chosen if chosen in LANGUAGES else system_language()


@functools.lru_cache(maxsize=None)
def _texts(lang: str) -> dict[str, str]:
    return (read_json(SCRIPT_DIR / "locale" / f"{lang}.json", {}) or {}) if lang != "en" else {}


def tr(text: str, **values: object) -> str:
    """`text` in the language of the shell, with {name} replaced from `values`."""
    out = _texts(language()).get(text, text)
    return re.sub(r"\{(\w+)\}", lambda m: str(values.get(m[1], m[0])), out) if values else out


def write_json(path: Path, data, indent: int | None = None) -> None:
    """Atomically writes JSON with mode 0600 (replaces symlinks instead of following them)."""
    _atomic_write(path, lambda fh: json.dump(data, fh, ensure_ascii=False, indent=indent), 0o600)


def write_text(path: Path, text: str, mode: int = 0o644) -> None:
    _atomic_write(path, lambda fh: fh.write(text), mode)


def load_palette() -> dict:
    palette = dict(DEFAULT_PALETTE)
    loaded = read_json(PALETTE_PATH, {})
    if isinstance(loaded, dict):
        palette.update({k: v.strip() for k, v in loaded.items() if isinstance(v, str) and v.strip()})
    return palette


def wayland_env() -> dict[str, str]:
    """Environment for desktop tools when started outside the session (e.g. by the bridge daemon)."""
    env = dict(os.environ)
    runtime = env.setdefault("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")
    env.setdefault("DBUS_SESSION_BUS_ADDRESS", f"unix:path={runtime}/bus")
    if not env.get("WAYLAND_DISPLAY"):
        socks = sorted(p.name for p in Path(runtime).glob("wayland-*") if not p.name.endswith(".lock"))
        env["WAYLAND_DISPLAY"] = socks[0] if socks else "wayland-1"
    if not env.get("HYPRLAND_INSTANCE_SIGNATURE"):
        dirs = sorted((d for d in (Path(runtime) / "hypr").glob("*") if d.is_dir()), key=lambda d: d.stat().st_mtime)
        if dirs:
            env["HYPRLAND_INSTANCE_SIGNATURE"] = dirs[-1].name
    return env


def run(cmd: list[str], timeout: float = 3.0, **kwargs) -> subprocess.CompletedProcess | None:
    """Runs a desktop command with the Wayland environment; returns None if it failed to start."""
    if not shutil.which(cmd[0]):
        return None
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, env=wayland_env(), **kwargs)
    except (OSError, subprocess.SubprocessError):
        return None


def hypr_dispatch(lua_expr: str) -> bool:
    """Runs a Hyprland (>= 0.55, Lua config) dispatcher such as 'hl.dsp.focus({ workspace = 2 })'."""
    res = run(["hyprctl", "dispatch", lua_expr])
    return bool(res and res.stdout.strip() == "ok")


def hypr_json(what: str):
    res = run(["hyprctl", "-j", what])
    try:
        return json.loads(res.stdout) if res and res.returncode == 0 else None
    except ValueError:
        return None


def notify(title: str, body: str = "") -> None:
    if shutil.which("notify-send"):
        subprocess.Popen(
            ["notify-send", "-a", "HyprLink", "--", title[:80], body[:240]],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            env=wayland_env(),
        )


# ---------------------------------------------------------------------------
# One-time migration of secrets/state that used to live in the repo or /tmp
# ---------------------------------------------------------------------------
_LEGACY_FILES = {
    "ai-config.json": "ai-config.json",
    "openai-oauth.json": "openai-oauth.json",
    "calendar-config.json": "calendar-config.json",
    "google-oauth-client.json": "google-oauth-client.json",
    "mobile-config.json": "mobile-config.json",
    "shell-audit.log": "shell-audit.log",
}


def migrate_legacy_files() -> None:
    private_dir(DATA_DIR)
    for old_name, new_name in _LEGACY_FILES.items():
        src, dst = SCRIPT_DIR / old_name, DATA_DIR / new_name
        if src.is_file() and not src.is_symlink() and not dst.exists():
            shutil.move(str(src), str(dst))
            os.chmod(dst, 0o644 if dst.suffix == ".pub" else 0o600)
    # Files that used to sit in world-writable /tmp are never trusted, only removed.
    for stale in (
        Path("/tmp/qs-shell-session.json"),
        Path(f"/tmp/qs-wl-paste-{os.getuid()}"),
        Path(f"/tmp/qs-clipboard-history-{os.getuid()}.json"),
        Path(f"/tmp/qs-phone-state-{os.getuid()}.json"),
        Path("/tmp/qs-ai-models-cache.json"),
        Path("/tmp/qs-ai-screen.jpg"),
        Path("/tmp/qs-ai-live.json"),
        Path("/tmp/qs-mobile-bridge.pid"),
        Path("/tmp/qs-calendar-cache.json"),
    ):
        try:
            if stale.lstat().st_uid == os.getuid():
                stale.unlink()
        except OSError:
            pass
