#!/usr/bin/env python3
"""Generates the shared colour palette (Quickshell, HyprLink, Hyprland borders, hyprlock, Ulauncher).

  theme-sync.py [default|dynamic|toggle] [wallpaper]
'default' uses the shell's own colour, 'dynamic' takes the strongest colour of the wallpaper.
All colours are Material 3 roles computed from that one colour (material.py).
"""
import colorsys
import json
import math
import os
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageEnhance

sys.path.insert(0, str(Path(__file__).resolve().parent))
import qs_common as qc  # noqa: E402

WALLPAPER_PATH = qc.HOME / ".config" / "hypr" / "wallpaper"
HYPRLOCK_COLORS_PATH = qc.HOME / ".config" / "hypr" / "hyprlock-colors.conf"
HYPRLOCK_BG_CACHE = qc.HOME / ".cache" / "hyprlock-bg.jpg"
HYPRLOCK_CLOCK_CACHE = qc.HOME / ".cache" / "hyprlock-clock.png"
ULAUNCHER_THEME_DIR = qc.HOME / ".config" / "ulauncher" / "user-themes" / "Graphite-Dark"
DEFAULT_PALETTE = qc.DEFAULT_PALETTE


def hls_to_hex(h: float, l: float, s: float) -> str:
    r, g, b = colorsys.hls_to_rgb(h % 1.0, max(0.0, min(1.0, l)), max(0.0, min(1.0, s)))
    return f"#{int(round(r * 255)):02x}{int(round(g * 255)):02x}{int(round(b * 255)):02x}"


def extract_palette(img_path: Path) -> dict:
    """Palette from the hue that covers the most colourful part of the wallpaper."""
    try:
        im = Image.open(img_path).convert("RGB").resize((72, 72))
        raw = im.tobytes()
        buckets = {}
        for i in range(0, len(raw), 3):
            r, g, b = raw[i], raw[i + 1], raw[i + 2]
            h, l, s = colorsys.rgb_to_hls(r / 255.0, g / 255.0, b / 255.0)
            if s < 0.16 or l < 0.10 or l > 0.88:
                continue
            hb = int(h * 24) % 24
            weight = (s ** 1.2) * (1.0 - abs(l - 0.52))
            buckets.setdefault(hb, []).append((weight, h, l, s))

        if buckets:
            best_bin = max(buckets.values(), key=lambda items: sum(x[0] for x in items))
            total_w = sum(x[0] for x in best_bin) or 1.0
            avg_h = sum(x[1] * x[0] for x in best_bin) / total_w
            avg_s = max(0.58, min(0.84, sum(x[3] * x[0] for x in best_bin) / total_w))
        else:
            avg_h, avg_s = 0.61, 0.75
    except Exception:
        return dict(DEFAULT_PALETTE)

    return qc.make_palette(hls_to_hex(avg_h, 0.70, avg_s), "dynamic")


def write_ulauncher_theme(p: dict) -> None:
    ULAUNCHER_THEME_DIR.mkdir(parents=True, exist_ok=True)
    manifest = {
        "manifest_version": "1",
        "name": "Graphite-Dark",
        "display_name": "HyprLink Shell",
        "extend_theme": "dark",
        "css_file": "theme.css",
        "css_file_gtk_3.20+": "theme-gtk-3.20.css",
        "matched_text_hl_colors": {
            "when_selected": p["onPrimary"],
            "when_not_selected": p["primary"],
        },
    }
    qc.write_text(ULAUNCHER_THEME_DIR / "manifest.json", json.dumps(manifest, indent=2) + "\n")

    css = f"""/* Ulauncher in the style of the shell, written by theme-sync.py */
window,
.window-frame,
decoration {{
    box-shadow: none;
    background: transparent;
    margin: 0;
}}

.app {{
    background-color: {p['surface']};
    border: none;
    border-radius: 28px;
    padding: 12px;
    margin: -20px;
    box-shadow: none;
}}

.input {{
    color: {p['onSurface']};
    background-color: {p['surfaceContainerHigh']};
    border: none;
    border-radius: 24px;
    padding: 10px 20px;
    margin: 2px 2px 8px 2px;
    font-family: "Google Sans Flex", "Adwaita Sans";
    font-size: 135%;
    caret-color: {p['primary']};
}}

.input *:selected,
.input *:focus,
*:selected:focus {{
    background-color: alpha({p['primary']}, 0.35);
    color: {p['onSurface']};
}}

.item-box {{
    border-radius: 20px;
    padding: 7px 14px;
    margin: 1px 2px;
    border: none;
}}

.selected.item-box {{
    background-color: {p['primary']};
    border: none;
}}

.item-name {{
    color: {p['onSurface']};
    font-family: "Google Sans Flex", "Adwaita Sans";
    font-size: 110%;
    font-weight: 500;
}}

.item-text {{
    color: {p['onSurfaceVariant']};
    font-family: "Google Sans Flex", "Adwaita Sans";
    font-size: 92%;
}}

.item-shortcut {{
    color: {p['onSurfaceVariant']};
    font-family: "Google Sans Flex", "Adwaita Sans";
    font-size: 95%;
    text-shadow: none;
}}

.selected.item-box .item-name,
.selected.item-box .item-text,
.selected.item-box .item-shortcut {{
    color: {p['onPrimary']};
    text-shadow: none;
}}

.prefs-btn {{
    border-radius: 16px;
    opacity: 0.65;
}}

.prefs-btn * {{
    box-shadow: none;
}}

.prefs-btn:hover {{
    background-color: {p['surfaceContainerHigh']};
    opacity: 1.0;
}}

.no-window-shadow {{
    margin: -20px;
}}
"""
    qc.write_text(ULAUNCHER_THEME_DIR / "theme.css", css)
    qc.write_text(ULAUNCHER_THEME_DIR / "theme-gtk-3.20.css",
        f'@import url("theme.css");\n.input {{ caret-color: {p["primary"]}; }}\n.selected.item-box {{ border: none; }}\n'
    )


def _hex_rgba(hex_col: str, alpha: str = "ff") -> str:
    clean = hex_col.lstrip("#")
    return f"rgba({clean}{alpha})"


def write_hyprlock_bg_cache(img_path: Path) -> None:
    """Pre-bakes a fast 1080p JPEG background (slightly dimmed) so hyprlock opens in ~50 ms."""
    try:
        if not img_path.is_file():
            return
        HYPRLOCK_BG_CACHE.parent.mkdir(parents=True, exist_ok=True)
        with Image.open(img_path) as im:
            im = im.convert("RGB")
            # Cover-scale to 1920x1080 so GPU upload + decode is tiny (~180 KB JPEG vs 3 MB 4K PNG)
            tw, th = 1920, 1080
            scale = max(tw / im.width, th / im.height)
            if scale < 1.0:
                im = im.resize((round(im.width * scale), round(im.height * scale)), Image.Resampling.LANCZOS)
            left = max(0, (im.width - tw) // 2)
            top = max(0, (im.height - th) // 2)
            im = im.crop((left, top, min(im.width, left + tw), min(im.height, top + th)))
            im = ImageEnhance.Brightness(im).enhance(0.82)

            fd, tmp_name = tempfile.mkstemp(prefix=".hyprlock-bg-", suffix=".jpg", dir=str(HYPRLOCK_BG_CACHE.parent))
            tmp = Path(tmp_name)
            fd_owned = True  # until os.fdopen() takes ownership of the descriptor
            try:
                os.fchmod(fd, 0o600)
                with os.fdopen(fd, "wb") as fh:
                    fd_owned = False
                    im.save(fh, format="JPEG", quality=92, optimize=True)
                os.replace(tmp, HYPRLOCK_BG_CACHE)
            except BaseException:
                if fd_owned:
                    os.close(fd)
                tmp.unlink(missing_ok=True)
                raise
    except Exception as exc:
        # Best effort: hyprlock falls back to the raw wallpaper, but never hide the reason.
        print(f"theme-sync: hyprlock background cache not written: {exc}", file=sys.stderr)


def _flower(side: int, petals: int, depth: float, turn: float) -> Image.Image:
    """Mask of a round shape with soft waves along its edge, as wide as `side`."""
    big, points = side * 4, []
    for i in range(1440):
        angle = math.tau * i / 1440
        reach = big / 2 * (1 + depth * math.cos(petals * angle + turn)) / (1 + depth)
        points.append((big / 2 + reach * math.cos(angle), big / 2 + reach * math.sin(angle)))
    mask = Image.new("L", (big, big), 0)
    ImageDraw.Draw(mask).polygon(points, fill=255)
    return mask.resize((side, side), Image.Resampling.LANCZOS)


def write_hyprlock_clock(p: dict) -> bool:
    """The two shapes behind hours and minutes, twice as large as shown (560 x 436, see hyprlock.conf)."""
    tmp = HYPRLOCK_CLOCK_CACHE.with_suffix(".tmp")
    try:
        HYPRLOCK_CLOCK_CACHE.parent.mkdir(parents=True, exist_ok=True)
        side, size = 600, (1120, 872)
        clock = Image.new("RGBA", size, (0, 0, 0, 0))
        clock.paste(Image.new("RGB", (side, side), p["primary"]), (0, 0), _flower(side, 9, 0.05, 0.3))
        clock.paste(Image.new("RGB", (side, side), p["tertiary"]), (size[0] - side, size[1] - side), _flower(side, 4, 0.1, math.pi))
        clock.save(tmp, format="PNG")
        os.replace(tmp, HYPRLOCK_CLOCK_CACHE)
        return True
    except Exception as exc:
        tmp.unlink(missing_ok=True)
        print(f"theme-sync: hyprlock clock shapes not written: {exc}", file=sys.stderr)
        return False


def write_hyprlock_theme(p: dict, img_path: Path = WALLPAPER_PATH) -> None:
    HYPRLOCK_COLORS_PATH.parent.mkdir(parents=True, exist_ok=True)
    # Dark digits need the shapes behind them; without the picture they are light
    shapes = write_hyprlock_clock(p) or HYPRLOCK_CLOCK_CACHE.is_file()
    conf = (
        "# Auto-generated by quickshell/theme-sync.py, do not edit by hand\n"
        f"$primary = {_hex_rgba(p['primary'])}\n"
        f"$primary_hex = ##{p['primary'].lstrip('#')}\n"
        f"$text = {_hex_rgba(p['onSurface'])}\n"
        f"$text_dim_hex = ##{p['onSurfaceVariant'].lstrip('#')}\n"
        f"$field = {_hex_rgba(p['surfaceContainerHigh'])}\n"
        f"$error = {_hex_rgba(p['error'])}\n"
        f"$hours = {_hex_rgba(p['onPrimary' if shapes else 'primary'])}\n"
        f"$minutes = {_hex_rgba(p['onTertiary' if shapes else 'tertiary'])}\n"
    )
    qc.write_text(HYPRLOCK_COLORS_PATH, conf)
    write_hyprlock_bg_cache(img_path)


def apply_hyprland_borders(p: dict) -> None:
    lua_code = (
        f'hl.config({{ general = {{ col = {{ '
        f'active_border = "{_hex_rgba(p["primary"])}", '
        f'inactive_border = "{_hex_rgba(p["outlineVariant"], "aa")}" '
        f'}} }} }})'
    )
    subprocess.run(
        ["hyprctl", "eval", lua_code],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        env=qc.wayland_env(),
        timeout=3,
    )


def main() -> None:
    # Mode can be passed as 'default', 'dynamic', or 'toggle'
    current_mode = (qc.read_json(qc.PALETTE_PATH, {}) or {}).get("mode", "default")

    arg = sys.argv[1] if len(sys.argv) > 1 else current_mode
    if arg == "toggle":
        mode = "dynamic" if current_mode == "default" else "default"
    elif arg in ("default", "dynamic"):
        mode = arg
    else:
        mode = current_mode

    img_path = Path(sys.argv[2]) if len(sys.argv) > 2 else WALLPAPER_PATH
    palette = extract_palette(img_path) if mode == "dynamic" else dict(DEFAULT_PALETTE)

    qc.write_text(qc.PALETTE_PATH, json.dumps(palette, indent=2) + "\n")

    write_ulauncher_theme(palette)
    write_hyprlock_theme(palette, img_path)
    apply_hyprland_borders(palette)


if __name__ == "__main__":
    main()
