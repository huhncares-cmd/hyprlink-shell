#!/usr/bin/env python3
"""Discover and terminate active background & system-tray desktop apps."""

from __future__ import annotations

import json
import os
import re
import signal
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import qs_common as qc  # noqa: E402

# Essential desktop/session/system processes that must never be listed as killable background apps.
PROTECTED_NAMES = {
    "systemd", "dbus-daemon", "dbus-broker", "dbus-broker-launch",
    "hyprland", "Hyprland", "quickshell", "qs", "mako", "hypridle", "hyprlock",
    "hyprpaper", "swww-daemon", "awww-daemon", "swaybg", "waybar",
    "pipewire", "pipewire-pulse", "wireplumber",
    "xdg-desktop-portal", "xdg-desktop-portal-hyprland", "xdg-desktop-portal-gtk",
    "xdg-document-portal", "xdg-permission-store",
    "polkit-gnome-authentication-agent-1", "polkit-kde-authentication-agent-1",
    "hyprpolkitagent", "gnome-keyring-daemon", "kwalletd6", "ssh-agent", "gpg-agent",
    "at-spi-bus-launcher", "at-spi2-registryd", "gvfsd", "gvfsd-fuse",
    "gvfs-udisks2-volume-monitor", "gvfs-gphoto2-volume-monitor", "gvfs-mtp-volume-monitor",
    "dconf-service", "gcr-ssh-agent", "evolution-source-registry",
    "mobile-bridge.py", "hyprlink", "kitty-console-service.py",
    "zsh", "bash", "fish", "sh", "tmux", "sshd", "login", "agetty",
    "python", "python3", "node", "agy", "antigravity", "code-tunnel",
}

# Known user-facing apps that often stay running in the background after their window is closed.
KNOWN_BG_APPS = {
    "nextcloud": "Nextcloud",
    "kdeconnect-indicator": "KDE Connect",
    "kdeconnectd": "KDE Connect Daemon",
    "discord": "Discord",
    "vesktop": "Vesktop",
    "armcord": "ArmCord",
    "steam": "Steam",
    "spotify": "Spotify",
    "telegram-desktop": "Telegram",
    "signal-desktop": "Signal",
    "element-desktop": "Element",
    "slack": "Slack",
    "teams-for-linux": "Teams",
    "thunderbird": "Thunderbird",
    "obsidian": "Obsidian",
    "syncthing": "Syncthing",
    "dropbox": "Dropbox",
    "onedrive": "OneDrive",
    "obs": "OBS Studio",
    "easyeffects": "EasyEffects",
    "localsend_app": "LocalSend",
    "ulauncher": "Ulauncher",
    "flameshot": "Flameshot",
    "solaar": "Solaar",
    "openrgb": "OpenRGB",
    "qbittorrent": "qBittorrent",
    "transmission-gtk": "Transmission",
    "keepassxc": "KeePassXC",
    "bitwarden": "Bitwarden",
    "1password": "1Password",
    "vlc": "VLC",
    "heroic": "Heroic Games",
    "lutris": "Lutris",
    "bottles": "Bottles",
    "whatsapp-for-linux": "WhatsApp",
    "ferdium": "Ferdium",
    "rambox": "Rambox",
    "mailnag": "Mailnag",
    "blueman-applet": "Blueman",
    "nm-applet": "NetworkManager Applet",
}


def _run(cmd: list[str], timeout: float = 2.5) -> str:
    try:
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, check=False)
        return res.stdout if res.returncode == 0 else ""
    except (OSError, subprocess.SubprocessError):
        return ""


def _read_proc_info(pid: int) -> dict | None:
    p = Path(f"/proc/{pid}")
    if not p.is_dir():
        return None
    try:
        st = p.stat()
        if st.st_uid != os.getuid():
            return None
        comm = (p / "comm").read_text(errors="ignore").strip()
        raw_cmd = (p / "cmdline").read_bytes()
        argv = [a.decode("utf-8", errors="ignore") for a in raw_cmd.split(b"\x00") if a]
        status_txt = (p / "status").read_text(errors="ignore")
    except OSError:
        return None

    ppid = 0
    rss_kb = 0
    for line in status_txt.splitlines():
        if line.startswith("PPid:"):
            try:
                ppid = int(line.split()[1])
            except (IndexError, ValueError):
                pass
        elif line.startswith("VmRSS:"):
            try:
                rss_kb = int(line.split()[1])
            except (IndexError, ValueError):
                pass
    return {
        "pid": pid,
        "ppid": ppid,
        "comm": comm,
        "argv": argv,
        "rss_mb": round(rss_kb / 1024.0, 1),
    }


def _pretty_name(comm: str, argv: list[str], fallback: str = "") -> str:
    low = comm.lower()
    if low in KNOWN_BG_APPS:
        return KNOWN_BG_APPS[low]
    if argv:
        base = Path(argv[0]).name.lower()
        if base in KNOWN_BG_APPS:
            return KNOWN_BG_APPS[base]
        if base.startswith("python") and len(argv) > 1:
            script = Path(argv[1]).name.lower()
            if script in KNOWN_BG_APPS:
                return KNOWN_BG_APPS[script]
    if fallback and not fallback.startswith(":") and "StatusNotifier" not in fallback:
        return fallback
    return comm or fallback or "Unknown"


_DBUS_BUS_RE = re.compile(r"^[:A-Za-z0-9._-]{1,255}$")
_DBUS_PATH_RE = re.compile(r"^/[A-Za-z0-9_/-]{0,255}$")


def _is_protected(info: dict) -> bool:
    comm = info.get("comm", "")
    low = comm.lower()
    if comm in PROTECTED_NAMES or low in PROTECTED_NAMES or low.startswith("python"):
        return True
    argv = info.get("argv") or []
    base = Path(argv[0]).name.lower() if argv else ""
    if base in PROTECTED_NAMES or base.startswith("python"):
        script = Path(argv[1]).name.lower() if len(argv) > 1 else ""
        if script in KNOWN_BG_APPS:
            return False
        if base in PROTECTED_NAMES or base.startswith("python") or script in PROTECTED_NAMES:
            return True
    if len(argv) > 1:
        script = Path(argv[1]).name.lower()
        if script in PROTECTED_NAMES:
            return True
    return False


def _tray_items() -> dict[int, dict]:
    """Resolves all active StatusNotifierWatcher tray items to their PIDs and display titles."""
    out = _run([
        "busctl", "--user", "get-property",
        "org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher",
        "org.kde.StatusNotifierWatcher", "RegisteredStatusNotifierItems",
    ])
    if not out:
        return {}
    found: dict[int, dict] = {}
    for entry in re.findall(r'"([^"]+)"', out):
        if "/" in entry:
            bus, path = entry.split("/", 1)
            path = "/" + path
        else:
            bus, path = entry, "/StatusNotifierItem"
        if not _DBUS_BUS_RE.fullmatch(bus) or not _DBUS_PATH_RE.fullmatch(path) or bus.startswith("-"):
            continue
        pid_out = _run([
            "busctl", "--user", "call",
            "org.freedesktop.DBus", "/org/freedesktop/DBus",
            "org.freedesktop.DBus", "GetConnectionUnixProcessID", "s", bus,
        ])
        m = re.search(r"\bu\s+(\d+)", pid_out)
        if not m:
            continue
        pid = int(m.group(1))
        title = ""
        for prop in ("Title", "Id"):
            p_out = _run([
                "busctl", "--user", "get-property",
                bus, path, "org.kde.StatusNotifierItem", prop,
            ], timeout=1.0)
            tm = re.search(r'"([^"]+)"', p_out)
            if tm and tm.group(1).strip():
                title = tm.group(1).strip()
                break
        found[pid] = {"title": title, "bus": bus}
    return found


def _hypr_window_pids() -> set[int]:
    out = _run(["hyprctl", "clients", "-j"])
    if not out:
        return set()
    try:
        clients = json.loads(out)
    except json.JSONDecodeError:
        return set()
    return {int(c["pid"]) for c in clients if isinstance(c, dict) and isinstance(c.get("pid"), int) and c["pid"] > 0}


def list_background_apps() -> dict:
    my_pid = os.getpid()
    uid = os.getuid()
    tray = _tray_items()
    window_pids = _hypr_window_pids()

    procs: dict[int, dict] = {}
    for entry in Path("/proc").iterdir():
        if not entry.name.isdigit():
            continue
        pid = int(entry.name)
        if pid == my_pid:
            continue
        info = _read_proc_info(pid)
        if info:
            procs[pid] = info

    # Map every process to its root ancestor within the same app family so RSS is aggregated nicely.
    children_by_ppid: dict[int, list[int]] = {}
    for pid, info in procs.items():
        children_by_ppid.setdefault(info["ppid"], []).append(pid)

    def subtree_rss(root_pid: int) -> float:
        seen = set()
        stack = [root_pid]
        total = 0.0
        while stack:
            cur = stack.pop()
            if cur in seen or cur not in procs:
                continue
            seen.add(cur)
            total += procs[cur]["rss_mb"]
            stack.extend(children_by_ppid.get(cur, []))
        return round(total, 1)

    def has_window(root_pid: int) -> bool:
        seen = set()
        stack = [root_pid]
        while stack:
            cur = stack.pop()
            if cur in seen:
                continue
            seen.add(cur)
            if cur in window_pids:
                return True
            stack.extend(children_by_ppid.get(cur, []))
        return False

    apps: list[dict] = []
    seen_pids: set[int] = set()

    # 1. All active SystemTray apps first (highest relevance)
    for pid, meta in tray.items():
        info = procs.get(pid)
        if not info:
            continue
        comm = info["comm"]
        if _is_protected(info):
            continue
        seen_pids.add(pid)
        name = _pretty_name(comm, info["argv"], meta.get("title", ""))
        apps.append({
            "pid": pid,
            "name": name,
            "comm": comm,
            "kind": "tray",
            "has_window": has_window(pid),
            "rss_mb": subtree_rss(pid),
        })

    # 2. Known background desktop apps currently running without an open Hyprland window
    for pid, info in procs.items():
        if pid in seen_pids:
            continue
        comm = info["comm"]
        argv = info["argv"]
        low = comm.lower()
        base = Path(argv[0]).name.lower() if argv else ""
        script = Path(argv[1]).name.lower() if (base.startswith("python") and len(argv) > 1) else ""
        if _is_protected(info):
            continue
        matched_key = next((k for k in (low, base, script) if k in KNOWN_BG_APPS), "")
        if not matched_key:
            continue
        # Skip worker/child processes whose parent is already the same app
        parent = procs.get(info["ppid"])
        if parent and parent["comm"].lower() == low:
            continue
        if has_window(pid):
            continue
        seen_pids.add(pid)
        apps.append({
            "pid": pid,
            "name": KNOWN_BG_APPS[matched_key],
            "comm": comm,
            "kind": "background",
            "has_window": False,
            "rss_mb": subtree_rss(pid),
        })

    apps.sort(key=lambda a: (0 if a["kind"] == "tray" else 1, -a["rss_mb"], a["name"].lower()))
    return {"ok": True, "apps": apps, "uid": uid}


def terminate_app(pid: int, force: bool = False) -> dict:
    info = _read_proc_info(pid)
    if not info:
        return {**list_background_apps(), "message": qc.tr("It is no longer running")}
    comm = info["comm"]
    if _is_protected(info):
        return {**list_background_apps(), "ok": False, "message": qc.tr("{name} belongs to the system and keeps running", name=comm)}
    sig = signal.SIGKILL if force else signal.SIGTERM
    try:
        os.kill(pid, sig)
    except OSError as exc:
        return {**list_background_apps(), "ok": False, "message": str(exc)}

    # Wait briefly so the returned list reflects the exited process immediately
    deadline = time.monotonic() + 0.6
    while time.monotonic() < deadline:
        if not Path(f"/proc/{pid}").exists():
            break
        time.sleep(0.05)

    still_alive = Path(f"/proc/{pid}").exists()
    res = list_background_apps()
    name = _pretty_name(comm, info["argv"])
    if still_alive:
        res["message"] = qc.tr("{name} is still running", name=name)
    else:
        res["message"] = qc.tr("Stopped {name}", name=name)
    return res


def main() -> int:
    args = sys.argv[1:]
    if not args or args[0] == "list":
        print(json.dumps(list_background_apps(), ensure_ascii=False))
        return 0
    if args[0] in ("stop", "kill") and len(args) >= 2 and args[1].isdigit():
        res = terminate_app(int(args[1]), force=(args[0] == "kill"))
        print(json.dumps(res, ensure_ascii=False))
        return 0
    print(json.dumps({"ok": False, "error": "Usage: background-apps.py [list | stop <pid> | kill <pid>]"}))
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
