#!/usr/bin/env python3
"""Hyprland Workspace Snapshots: save, restore, update, and delete window layouts."""

from __future__ import annotations

import argparse
import configparser
import json
import os
import re
import secrets
import shlex
import shutil
import subprocess
import sys
import time
import urllib.parse
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import qs_common as qc  # noqa: E402

SNAPSHOTS_FILE = qc.data_path("workspaces.json")

IGNORE_CLASSES = {
    "", "ulauncher", "wofi", "rofi", "fuzzel", "quickshell", "qs",
    "kdialog", "zenity", "xdg-desktop-portal-gtk", "polkit-gnome-authentication-agent-1",
    "scrcpy", "emote",
}

KNOWN_CLASS_CMDS: dict[str, list[str]] = {
    "google-chrome": ["google-chrome-stable"],
    "google-chrome-stable": ["google-chrome-stable"],
    "chromium": ["chromium"],
    "firefox": ["firefox"],
    "zen": ["zen-browser"],
    "zen-alpha": ["zen-browser"],
    "brave-browser": ["brave"],
    "discord": ["discord"],
    "vesktop": ["vesktop"],
    "notion": ["notion-app"],
    "notion-app": ["notion-app"],
    "org.keepassxc.keepassxc": ["keepassxc"],
    "keepassxc": ["keepassxc"],
    "spotify": ["spotify"],
    "obsidian": ["obsidian"],
    "org.gnome.nautilus": ["nautilus", "-w"],
    "nautilus": ["nautilus", "-w"],
    "kitty": ["kitty"],
    "code": ["code"],
    "code-url-handler": ["code"],
    "cursor": ["cursor"],
    "antigravity": ["antigravity"],
    "org.telegram.desktop": ["telegram-desktop"],
    "signal": ["signal-desktop"],
    "gimp": ["gimp"],
    "vlc": ["vlc"],
    "thunderbird": ["thunderbird"],
    "libreoffice-writer": ["libreoffice", "--writer"],
    "libreoffice-calc": ["libreoffice", "--calc"],
    "libreoffice-impress": ["libreoffice", "--impress"],
}

TERMINAL_CLASSES = {"kitty", "alacritty", "foot", "wezterm", "org.wezfurlong.wezterm", "com.mitchellh.ghostty"}
SHELL_NAMES = {"bash", "zsh", "fish", "sh", "dash", "nu", "elvish"}
TERMINAL_HELPER_COMMS = {
    "kitten", "kitty", "bwrap", "gitstatusd", "gitstatusd-linux-x86_64",
    "ssh-agent", "gpg-agent", "starship", "oh-my-posh", "zoxide", "direnv",
    "dbus-launch", "dbus-daemon", "at-spi-bus-launcher",
}
NAUTILUS_CLASSES = {"org.gnome.nautilus", "nautilus"}

# Only these start again with a saved terminal; anything else (git push, rsync --delete, a login with a
# password in it) opens just the folder. Editors get their files back, no program gets its options back.
EDITORS = {"nvim", "vim", "vi", "hx", "helix", "nano", "micro", "kak"}
RESTARTABLE = EDITORS | {
    "agy", "claude", "codex", "gemini", "opencode",
    "btop", "htop", "top", "nvtop", "bottom", "btm", "ncdu", "cava",
    "lazygit", "lazydocker", "tig", "yazi", "ranger", "lf", "nnn", "mc", "ncspot",
}
INTERPRETERS = re.compile(r"(python[\d.]*|node|perl|ruby|bash|sh)$")


# ---------------------------------------------------------------------------
# Process, D-Bus & .desktop introspection
# ---------------------------------------------------------------------------
def _proc_tree() -> tuple[dict[int, list[int]], dict[int, tuple[int, int]]]:
    """Returns (ppid -> [child_pids], pid -> (pgrp, tpgid))."""
    children: dict[int, list[int]] = {}
    pgroups: dict[int, tuple[int, int]] = {}
    for entry in Path("/proc").iterdir():
        if not entry.name.isdigit():
            continue
        try:
            stat = (entry / "stat").read_text(encoding="utf-8", errors="ignore")
            rparen = stat.rfind(")")
            if rparen < 0:
                continue
            fields = stat[rparen + 2:].split()
            pid = int(entry.name)
            ppid = int(fields[1])
            pgrp = int(fields[2])
            tpgid = int(fields[5])
            children.setdefault(ppid, []).append(pid)
            pgroups[pid] = (pgrp, tpgid)
        except (OSError, ValueError, IndexError):
            continue
    return children, pgroups


def _nautilus_open_locations() -> list[str]:
    """Reads all currently open Nautilus folder paths via org.freedesktop.FileManager1.OpenLocations."""
    res = qc.run(
        [
            "busctl", "--user", "get-property",
            "org.freedesktop.FileManager1",
            "/org/freedesktop/FileManager1",
            "org.freedesktop.FileManager1",
            "OpenLocations",
        ],
        timeout=1.5,
    )
    paths: list[str] = []
    if res and res.returncode == 0 and res.stdout:
        for uri in re.findall(r'"(file://[^"]+)"', res.stdout):
            decoded = urllib.parse.unquote(uri[7:])
            if os.path.isdir(decoded):
                paths.append(decoded)
    return paths


def _proc_cmdline(pid: int) -> list[str]:
    try:
        raw = Path(f"/proc/{pid}/cmdline").read_bytes()
        return [p.decode("utf-8", errors="replace") for p in raw.split(b"\0") if p]
    except OSError:
        return []


def _proc_cwd(pid: int) -> str:
    try:
        p = os.readlink(f"/proc/{pid}/cwd")
        return p if os.path.isdir(p) else ""
    except OSError:
        return ""


def _proc_comm(pid: int) -> str:
    try:
        return Path(f"/proc/{pid}/comm").read_text(encoding="utf-8", errors="ignore").strip()
    except OSError:
        return ""


def _short_path(path: str) -> str:
    home = str(qc.HOME)
    if path == home:
        return "~"
    if path.startswith(home + "/"):
        rel = "~" + path[len(home):]
        if len(rel) <= 36:
            return rel
        parts = Path(path).parts
        return f"~/…/{parts[-2]}/{parts[-1]}" if len(parts) >= 2 else rel
    return path


def _desktop_exec_for_class(cls: str) -> list[str]:
    target = (cls or "").strip().lower()
    if not target:
        return []
    dirs = [qc.HOME / ".local/share/applications", Path("/usr/share/applications")]
    fallback: list[str] = []
    for d in dirs:
        if not d.is_dir():
            continue
        for f in d.glob("*.desktop"):
            stem = f.stem.lower()
            try:
                text = f.read_text(encoding="utf-8", errors="ignore")
            except OSError:
                continue
            if target not in text.lower() and stem != target:
                continue
            cp = configparser.ConfigParser(interpolation=None, strict=False)
            try:
                cp.read_string(text)
            except configparser.Error:
                continue
            if not cp.has_section("Desktop Entry"):
                continue
            sec = cp["Desktop Entry"]
            if sec.get("NoDisplay", "").lower() == "true":
                continue
            exec_raw = sec.get("Exec", "").strip()
            if not exec_raw:
                continue
            wm_class = sec.get("StartupWMClass", "").strip().lower()
            try:
                parts = [p for p in shlex.split(exec_raw) if not re.fullmatch(r"%[a-zA-Z]", p)]
            except ValueError:
                continue
            if not parts:
                continue
            if wm_class == target or stem == target:
                return parts
            if not fallback and (target in wm_class or target in stem):
                fallback = parts
    return fallback


def _restartable(args: list[str], cwd: str) -> list[str]:
    """The part of a terminal command that may run again by itself, [] if it must not."""
    if len(args) > 1 and INTERPRETERS.match(Path(args[0]).name):
        args = args[1:]  # a script like ranger shows up as "python3 /usr/bin/ranger"
    name = Path(args[0]).name if args else ""
    if name not in RESTARTABLE:
        return []
    if name not in EDITORS:
        return [name]
    files = [a for a in args[1:] if not a.startswith(("-", "+")) and os.path.isfile(os.path.join(cwd or str(qc.HOME), a))]
    return [name, *files[:12]]


def _in_shell(program: list[str], shell_bin: str) -> list[str]:
    """Runs `program` in an interactive shell: PATH and aliases load, and leaving it ends up in the shell."""
    quoted = " ".join(shlex.quote(a) for a in program)
    return [shell_bin, "-ic", f"{quoted}; exec {shlex.quote(shell_bin)}"]


def _clean_window(win: dict) -> dict:
    """Layouts saved by older versions hold the full command of a terminal and its title."""
    win = {k: v for k, v in win.items() if k != "title"}
    cmd = win.get("cmd")
    if not isinstance(cmd, list) or str(win.get("class") or "").lower() not in TERMINAL_CLASSES or "-ic" not in cmd:
        return win
    at = cmd.index("-ic")
    try:
        old = shlex.split(str(cmd[at + 1]).rsplit("; exec ", 1)[0])
    except (IndexError, ValueError):
        old = []
    program = _restartable(old, str(win.get("cwd") or ""))
    win["cmd"] = cmd[:at - 1] + (_in_shell(program, str(cmd[at - 1])) if program else [])
    if not program:
        win["label"] = str(cmd[0]) + (f" ({_short_path(str(win['cwd']))})" if win.get("cwd") else "")
    return win


def _resolve_terminal(
    pid: int,
    cls: str,
    title: str,
    children_map: dict[int, list[int]],
    pgroups: dict[int, tuple[int, int]],
) -> tuple[list[str], str, str]:
    """Resolves exact shell working directory and any active foreground program (agy, nvim, btop, ...)."""
    cwd = ""
    shell_bin = os.environ.get("SHELL") or "/bin/zsh"
    fg_cmd: list[str] = []

    # 1. Locate the real shell child (ignoring kitty's background `kitten __watch_conf__` / `__atexit__` helpers!)
    shell_pid: int | None = None
    for child in children_map.get(pid, []):
        comm = _proc_comm(child)
        if comm in TERMINAL_HELPER_COMMS:
            continue
        if comm in SHELL_NAMES:
            shell_pid = child
            c_cmdline = _proc_cmdline(child)
            if c_cmdline and os.path.isfile(c_cmdline[0].lstrip("-")):
                shell_bin = c_cmdline[0].lstrip("-")
            elif shutil.which(comm):
                shell_bin = shutil.which(comm) or shell_bin
            c_cwd = _proc_cwd(child)
            if c_cwd:
                cwd = c_cwd
            break

    # 2. If a shell was found, inspect its active foreground job (via TTY foreground process group `tpgid`)
    if shell_pid is not None:
        shell_tpgid = pgroups.get(shell_pid, (0, 0))[1]
        shell_kids = [k for k in children_map.get(shell_pid, []) if _proc_comm(k) not in TERMINAL_HELPER_COMMS]
        # Prefer the child actually in the TTY foreground process group
        fg_child = next((k for k in shell_kids if shell_tpgid > 0 and pgroups.get(k, (0, 0))[0] == shell_tpgid), None)
        if fg_child is None and shell_kids:
            fg_child = shell_kids[0]
        if fg_child is not None:
            g_cwd = _proc_cwd(fg_child)
            if g_cwd:
                cwd = g_cwd
            g_cmd = _proc_cmdline(fg_child)
            if g_cmd:
                fg_cmd = g_cmd
    else:
        # Direct command launched inside terminal without an intermediate shell
        for child in children_map.get(pid, []):
            comm = _proc_comm(child)
            if comm in TERMINAL_HELPER_COMMS:
                continue
            c_cwd = _proc_cwd(child)
            if c_cwd:
                cwd = c_cwd
            c_cmd = _proc_cmdline(child)
            if c_cmd:
                fg_cmd = c_cmd
                break

    # Fallback to explicit directory in title or terminal process cwd
    if not cwd:
        t = (title or "").strip()
        if t and (t.startswith("~/") or t.startswith("/") or t == "~"):
            expanded = os.path.expanduser(t)
            if os.path.isdir(expanded):
                cwd = expanded
    if not cwd:
        cwd = _proc_cwd(pid) or str(qc.HOME)

    binary = "kitty" if cls.lower() == "kitty" else cls.lower()
    if not shutil.which(binary):
        binary = "kitty"
    cmd = [binary]
    if cwd and os.path.isdir(cwd):
        if binary in ("kitty", "foot"):
            cmd += ["--directory", cwd]
        elif binary == "alacritty":
            cmd += ["--working-directory", cwd]
    program = _restartable(fg_cmd, cwd)
    if program:
        cmd += _in_shell(program, shell_bin)
    label = f"{binary} · {program[0]}" if program else binary
    if cwd:
        label += f" ({_short_path(cwd)})"
    return cmd, cwd, label


def _resolve_nautilus(title: str, nautilus_pool: list[str]) -> tuple[list[str], str, str]:
    """Matches a Nautilus window title to its exact open directory via org.freedesktop.FileManager1."""
    t = (title or "").strip()
    chosen = ""
    home = str(qc.HOME)

    if t.lower() in ("home", qc.HOME.name.lower()):
        chosen = home
        if home in nautilus_pool:
            nautilus_pool.remove(home)
    elif nautilus_pool:
        # Exact basename match first
        for idx, p in enumerate(nautilus_pool):
            if Path(p).name == t:
                chosen = nautilus_pool.pop(idx)
                break
        if not chosen:
            for idx, p in enumerate(nautilus_pool):
                if Path(p).name.lower() == t.lower():
                    chosen = nautilus_pool.pop(idx)
                    break
        if not chosen and len(nautilus_pool) == 1:
            chosen = nautilus_pool.pop(0)

    if chosen and os.path.isdir(chosen):
        return ["nautilus", "-w", chosen], chosen, f"Nautilus ({_short_path(chosen)})"
    return ["nautilus", "-w"], "", "Nautilus"


def _resolve_launch(
    win: dict,
    children_map: dict[int, list[int]],
    pgroups: dict[int, tuple[int, int]],
    nautilus_pool: list[str],
) -> tuple[list[str], str, str]:
    pid = int(win.get("pid") or 0)
    cls = str(win.get("class") or win.get("initialClass") or "").strip()
    cls_l = cls.lower()
    title = str(win.get("title") or "").strip()

    if cls_l in TERMINAL_CLASSES:
        return _resolve_terminal(pid, cls, title, children_map, pgroups)

    if cls_l in NAUTILUS_CLASSES:
        return _resolve_nautilus(title, nautilus_pool)

    cmdline = _proc_cmdline(pid) if pid > 0 else []
    cwd = _proc_cwd(pid) if pid > 0 else ""

    # Browsers: keep profile flag if set, strip noisy internal flags
    if any(b in cls_l for b in ("chrome", "chromium", "firefox", "zen", "brave")):
        base = list(KNOWN_CLASS_CMDS.get(cls_l) or _desktop_exec_for_class(cls) or [cls_l])
        profile = next((a for a in cmdline if a.startswith("--profile-directory=")), "")
        if profile:
            base.append(profile)
        return base, "", (cls.split(".")[-1] or base[0])

    # Code editors (VS Code / Cursor / Antigravity): preserve project folder if detectable
    if cls_l in ("code", "code-url-handler", "cursor", "antigravity"):
        base = list(KNOWN_CLASS_CMDS.get(cls_l) or [cls_l])
        folder = next((a for a in cmdline[1:] if a and not a.startswith("-") and os.path.exists(a)), "")
        if folder:
            base.append(folder)
            return base, folder, f"{base[0]} ({_short_path(folder)})"
        return base, "", base[0]

    if cls_l in KNOWN_CLASS_CMDS:
        cmd = list(KNOWN_CLASS_CMDS[cls_l])
        return cmd, cwd, cls.split(".")[-1]

    desktop_cmd = _desktop_exec_for_class(cls)
    if desktop_cmd:
        return desktop_cmd, cwd, cls.split(".")[-1]

    if cmdline and shutil.which(cmdline[0]):
        return [cmdline[0]], cwd, Path(cmdline[0]).name

    return ([cls_l] if shutil.which(cls_l) else []), cwd, (cls or title or "App")


# ---------------------------------------------------------------------------
# Snapshot Storage & Capture
# ---------------------------------------------------------------------------
def load_snapshots() -> list[dict]:
    data = qc.read_json(SNAPSHOTS_FILE, [])
    items = [s for s in data if isinstance(s, dict) and s.get("id")] if isinstance(data, list) else []
    cleaned = [
        {**s, "windows": [_clean_window(w) for w in s["windows"] if isinstance(w, dict)]} if isinstance(s.get("windows"), list) else s
        for s in items
    ]
    if cleaned != items:
        for old, new in zip(items, cleaned):
            if old != new:
                new["summary"] = " · ".join(dict.fromkeys(str(w.get("label") or "") for w in new["windows"]))[:140]
        save_snapshots(cleaned)  # old commands may hold passwords: off the disk at once
    return cleaned


def save_snapshots(items: list[dict]) -> list[dict]:
    qc.write_json(SNAPSHOTS_FILE, items[:40], indent=2)
    return items[:40]


def _monitor_map() -> dict[int, dict]:
    mons = qc.hypr_json("monitors") or []
    out: dict[int, dict] = {}
    for m in mons:
        scale = float(m.get("scale") or 1.0) or 1.0
        out[int(m.get("id", 0))] = {
            "id": int(m.get("id", 0)),
            "name": str(m.get("name") or ""),
            "x": int(m.get("x") or 0),
            "y": int(m.get("y") or 0),
            "w": max(1, round(int(m.get("width") or 1920) / scale)),
            "h": max(1, round(int(m.get("height") or 1080) / scale)),
            "focused": bool(m.get("focused")),
        }
    return out


def capture_windows(scope: str = "current") -> tuple[int, list[dict]]:
    active_ws = qc.hypr_json("activeworkspace") or {}
    active_ws_id = int(active_ws.get("id") or 1)
    clients = qc.hypr_json("clients") or []
    mons = _monitor_map()
    children_map, pgroups = _proc_tree()
    nautilus_pool = _nautilus_open_locations()

    captured: list[dict] = []
    for c in clients:
        ws = c.get("workspace") or {}
        ws_id = int(ws.get("id", -1) or -1)
        if not c.get("mapped", True) or c.get("hidden", False) or ws_id < 1:
            continue
        if scope == "current" and ws_id != active_ws_id:
            continue
        cls = str(c.get("class") or c.get("initialClass") or "").strip()
        if cls.lower() in IGNORE_CLASSES:
            continue

        cmd, cwd, label = _resolve_launch(c, children_map, pgroups, nautilus_pool)
        if not cmd:
            continue

        mon = mons.get(int(c.get("monitor") or 0)) or next(iter(mons.values()), {"x": 0, "y": 0, "w": 1920, "h": 1080})
        at = c.get("at") or [mon["x"], mon["y"]]
        size = c.get("size") or [800, 600]
        rel_x = round(max(0.0, min(1.0, (int(at[0]) - mon["x"]) / mon["w"])), 4)
        rel_y = round(max(0.0, min(1.0, (int(at[1]) - mon["y"]) / mon["h"])), 4)
        rel_w = round(max(0.08, min(1.0, int(size[0]) / mon["w"])), 4)
        rel_h = round(max(0.08, min(1.0, int(size[1]) / mon["h"])), 4)

        captured.append({
            "class": cls,
            "initialClass": str(c.get("initialClass") or cls),
            "label": label[:64],
            "cmd": cmd,
            "cwd": cwd,
            "workspace": ws_id,
            "floating": bool(c.get("floating")),
            "pinned": bool(c.get("pinned")),
            "fullscreen": int(c.get("fullscreen") or 0),
            "rel_x": rel_x,
            "rel_y": rel_y,
            "rel_w": rel_w,
            "rel_h": rel_h,
        })

    # Spatial order: tiled left-to-right, top-to-bottom first; floating windows last
    captured.sort(key=lambda w: (w["workspace"], 1 if w["floating"] else 0, round(w["rel_x"], 1), round(w["rel_y"], 1)))
    return active_ws_id, captured


def list_payload(message: str = "") -> dict:
    active_ws_id, current_wins = capture_windows("current")
    snaps = load_snapshots()
    return {
        "ok": True,
        "active_workspace": active_ws_id,
        "active_windows": [{"class": w["class"], "label": w["label"]} for w in current_wins],
        "snapshots": snaps,
        "message": message,
    }


def save_snapshot(name: str, scope: str = "current", overwrite_id: str = "") -> dict:
    scope = "all" if scope == "all" else "current"
    ws_id, wins = capture_windows(scope)
    if not wins:
        return {**list_payload(), "ok": False, "error": qc.tr("There are no open windows here.")}

    snaps = load_snapshots()
    clean_name = (name or "").strip()[:48]
    if not clean_name and overwrite_id:
        old = next((s for s in snaps if s["id"] == overwrite_id), None)
        clean_name = str(old["name"]) if old else ""
    if not clean_name:
        clean_name = qc.tr("Workspace {id}", id=ws_id) if scope == "current" else qc.tr("All workspaces")

    existing = next((s for s in snaps if (overwrite_id and s["id"] == overwrite_id) or s["name"].lower() == clean_name.lower()), None)
    snap_id = existing["id"] if existing else secrets.token_hex(4)

    entry = {
        "id": snap_id,
        "name": clean_name,
        "scope": scope,
        "source_workspace": ws_id,
        "saved_at": time.strftime("%b %d %H:%M"),
        "updated": time.time(),
        "window_count": len(wins),
        "summary": " · ".join(dict.fromkeys(w["label"] for w in wins))[:140],
        "windows": wins,
    }
    snaps = [entry] + [s for s in snaps if s["id"] != snap_id]
    save_snapshots(snaps)
    windows = qc.tr("1 window") if len(wins) == 1 else qc.tr("{n} windows", n=len(wins))
    qc.notify(qc.tr("Workspace saved"), f"{clean_name}, {windows}")
    return list_payload(qc.tr("Saved {name}, {windows}", name=clean_name, windows=windows))


def delete_snapshot(snap_id: str) -> dict:
    snaps = load_snapshots()
    target = next((s for s in snaps if s["id"] == snap_id), None)
    snaps = [s for s in snaps if s["id"] != snap_id]
    save_snapshots(snaps)
    return list_payload(qc.tr("Deleted {name}", name=target["name"]) if target else "")


# ---------------------------------------------------------------------------
# Restore Engine (runs detached so UI closes smoothly)
# ---------------------------------------------------------------------------
def _lua_quote(s: str) -> str:
    return (
        '"'
        + s.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\r", "\\r")
        .replace("\n", "\\n")
        .replace("\x00", "")
        + '"'
    )


def _target_monitor_for_ws(ws_id: int) -> dict:
    mons = _monitor_map()
    ws_list = qc.hypr_json("workspaces") or []
    ws_mon_name = next((str(w.get("monitor") or "") for w in ws_list if int(w.get("id", -1)) == ws_id), "")
    if ws_mon_name:
        found = next((m for m in mons.values() if m["name"] == ws_mon_name), None)
        if found:
            return found
    return next((m for m in mons.values() if m["focused"]), next(iter(mons.values()), {"x": 0, "y": 0, "w": 1920, "h": 1080}))


def _restore_worker(snap_id: str, target_ws_arg: int) -> None:
    snap = next((s for s in load_snapshots() if s["id"] == snap_id), None)
    if not snap:
        return
    wins: list[dict] = snap.get("windows") or []
    if not wins:
        return

    scope = snap.get("scope", "current")
    active_ws_id = target_ws_arg if target_ws_arg > 0 else int((qc.hypr_json("activeworkspace") or {}).get("id") or 1)
    if scope == "current":
        qc.hypr_dispatch(f"hl.dsp.focus({{ workspace = {active_ws_id} }})")

    before_addrs = {str(c.get("address") or "") for c in (qc.hypr_json("clients") or [])}
    planned: list[tuple[dict, int, dict]] = []

    for w in wins:
        ws = active_ws_id if scope == "current" else int(w.get("workspace") or active_ws_id)
        mon = _target_monitor_for_ws(ws)
        cmd_list = w.get("cmd") or []
        if not cmd_list:
            continue
        cmd_str = " ".join(shlex.quote(str(a)) for a in cmd_list)
        cwd = str(w.get("cwd") or "")
        if cwd and os.path.isdir(cwd) and str(cmd_list[0]) not in ("kitty", "foot", "alacritty", "nautilus"):
            cmd_str = f"sh -c {shlex.quote(f'cd {shlex.quote(cwd)} && exec {cmd_str}')}"

        rules = [f'workspace = "{ws} silent"']
        if w.get("floating"):
            px = round(mon["x"] + float(w.get("rel_x", 0.1)) * mon["w"])
            py = round(mon["y"] + float(w.get("rel_y", 0.1)) * mon["h"])
            pw = max(240, round(float(w.get("rel_w", 0.5)) * mon["w"]))
            ph = max(180, round(float(w.get("rel_h", 0.5)) * mon["h"]))
            rules.append("float = true")
            rules.append(f'move = "{px} {py}"')
            rules.append(f'size = "{pw} {ph}"')
            if w.get("pinned"):
                rules.append("pin = true")

        lua_expr = f"hl.dsp.exec_cmd({_lua_quote(cmd_str)}, {{ {', '.join(rules)} }})"
        qc.hypr_dispatch(lua_expr)
        planned.append((w, ws, mon))
        # Small stagger so Hyprland maps tiled windows in exact saved spatial order
        time.sleep(0.28)

    # Track newly mapped windows up to 6s and finalize fullscreen / tiled split proportions
    matched: dict[int, str] = {}
    deadline = time.monotonic() + 6.0
    while len(matched) < len(planned) and time.monotonic() < deadline:
        time.sleep(0.3)
        now_clients = qc.hypr_json("clients") or []
        used_addrs = set(matched.values())
        for idx, (spec, ws, _mon) in enumerate(planned):
            if idx in matched:
                continue
            want = {str(spec.get("class") or "").lower(), str(spec.get("initialClass") or "").lower()}
            for c in now_clients:
                addr = str(c.get("address") or "")
                if not addr or addr in before_addrs or addr in used_addrs:
                    continue
                got = {str(c.get("class") or "").lower(), str(c.get("initialClass") or "").lower()}
                if want & got:
                    matched[idx] = addr
                    used_addrs.add(addr)
                    # Ensure window landed on intended workspace (some single-instance apps ignore exec rules)
                    cur_ws = int((c.get("workspace") or {}).get("id", -1) or -1)
                    if cur_ws != ws:
                        qc.hypr_dispatch(f'hl.dsp.window.move({{ workspace = {ws}, follow = false, window = "address:{addr}" }})')
                    if spec.get("floating") and not c.get("floating"):
                        qc.hypr_dispatch(f'hl.dsp.window.float({{ action = "set", window = "address:{addr}" }})')
                    break

    # Apply fullscreen & proportional tiled resize after windows settle
    time.sleep(0.35)
    now_by_addr = {str(c.get("address") or ""): c for c in (qc.hypr_json("clients") or [])}
    for idx, addr in matched.items():
        spec, _ws, mon = planned[idx]
        cur = now_by_addr.get(addr)
        if not cur:
            continue
        if spec.get("floating"):
            px = round(mon["x"] + float(spec.get("rel_x", 0.1)) * mon["w"])
            py = round(mon["y"] + float(spec.get("rel_y", 0.1)) * mon["h"])
            pw = max(240, round(float(spec.get("rel_w", 0.5)) * mon["w"]))
            ph = max(180, round(float(spec.get("rel_h", 0.5)) * mon["h"]))
            qc.hypr_dispatch(f'hl.dsp.window.resize({{ x = {pw}, y = {ph}, relative = false, window = "address:{addr}" }})')
            qc.hypr_dispatch(f'hl.dsp.window.move({{ x = {px}, y = {py}, window = "address:{addr}" }})')
            if spec.get("pinned") and not cur.get("pinned"):
                qc.hypr_dispatch(f'hl.dsp.window.pin({{ window = "address:{addr}" }})')
        else:
            # Adjust tiled window ratio if significantly off from saved proportions
            target_w = round(float(spec.get("rel_w", 0.5)) * mon["w"])
            target_h = round(float(spec.get("rel_h", 0.5)) * mon["h"])
            cur_size = cur.get("size") or [target_w, target_h]
            dx = target_w - int(cur_size[0])
            dy = target_h - int(cur_size[1])
            if abs(dx) > 45 or abs(dy) > 45:
                qc.hypr_dispatch(f'hl.dsp.window.resize({{ x = {dx}, y = {dy}, relative = true, window = "address:{addr}" }})')
        if int(spec.get("fullscreen") or 0) > 0:
            qc.hypr_dispatch(f'hl.dsp.focus({{ window = "address:{addr}" }})')
            qc.hypr_dispatch('hl.dsp.window.fullscreen({ mode = "fullscreen", action = "set" })')

    qc.notify(qc.tr("Workspace opened"), snap["name"])


def restore_snapshot(snap_id: str, target_ws: int = 0) -> dict:
    snap = next((s for s in load_snapshots() if s["id"] == snap_id), None)
    if not snap:
        return {**list_payload(), "ok": False, "error": qc.tr("This layout no longer exists.")}
    subprocess.Popen(
        ["python3", str(Path(__file__).resolve()), "--restore-worker", snap_id, str(int(target_ws))],
        env=qc.wayland_env(),
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    return list_payload(qc.tr("Opening {name}…", name=snap["name"]))


def main() -> None:
    p = argparse.ArgumentParser(description="Hyprland Workspace Snapshots")
    p.add_argument("--list", action="store_true")
    p.add_argument("--save", nargs="?", const="", default=None)
    p.add_argument("--scope", choices=("current", "all"), default="current")
    p.add_argument("--overwrite", default="")
    p.add_argument("--restore", metavar="ID")
    p.add_argument("--workspace", type=int, default=0)
    p.add_argument("--delete", metavar="ID")
    p.add_argument("--restore-worker", nargs=2, metavar=("ID", "WS"))
    a = p.parse_args()

    def out(data: dict) -> None:
        print(json.dumps(data, ensure_ascii=False))

    if a.restore_worker:
        _restore_worker(a.restore_worker[0], int(a.restore_worker[1]))
    elif a.save is not None:
        out(save_snapshot(a.save, scope=a.scope, overwrite_id=a.overwrite))
    elif a.restore:
        out(restore_snapshot(a.restore, target_ws=a.workspace))
    elif a.delete:
        out(delete_snapshot(a.delete))
    else:
        out(list_payload())


if __name__ == "__main__":
    main()
