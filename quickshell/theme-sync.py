#!/usr/bin/env python3
"""Generates the shared colour palette (Quickshell, HyprLink app, Hyprland borders, Ulauncher).

  theme-sync.py [default|dynamic|toggle] [wallpaper]
'default' is the Graphite palette, 'dynamic' derives the accent from the wallpaper.
"""
import colorsys
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageEnhance, ImageFilter

sys.path.insert(0, str(Path(__file__).resolve().parent))
import qs_common as qc  # noqa: E402

WALLPAPER_PATH = qc.HOME / ".config" / "hypr" / "wallpaper"
HYPRLOCK_COLORS_PATH = qc.HOME / ".config" / "hypr" / "hyprlock-colors.conf"
HYPRLOCK_BG_CACHE = qc.HOME / ".cache" / "hyprlock-bg.jpg"
ULAUNCHER_THEME_DIR = qc.HOME / ".config" / "ulauncher" / "user-themes" / "Graphite-Dark"
DEFAULT_PALETTE = {
    **{k: v for k, v in qc.DEFAULT_PALETTE.items() if k not in ("success", "warning", "danger")},
    "borderActiveRgba": "rgba(7aa2f7ee)",
    "borderActiveEndRgba": "rgba(3d59a1cc)",
    "borderInactiveRgba": "rgba(2b3240cc)",
}


def hls_to_hex(h: float, l: float, s: float) -> str:
    r, g, b = colorsys.hls_to_rgb(h % 1.0, max(0.0, min(1.0, l)), max(0.0, min(1.0, s)))
    return f"#{int(round(r * 255)):02x}{int(round(g * 255)):02x}{int(round(b * 255)):02x}"


def extract_palette(img_path: Path) -> dict:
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

    accent = hls_to_hex(avg_h, 0.70, avg_s)
    accent_soft = hls_to_hex(avg_h, 0.20, avg_s * 0.62)
    accent_cyan = hls_to_hex((avg_h + 0.06) % 1.0, 0.74, min(0.88, avg_s * 1.05))
    accent_dim = hls_to_hex(avg_h, 0.44, avg_s * 0.72)

    # Subtle wallpaper-tinted graphite surfaces (keeps the adult dark studio look!)
    bg_base = hls_to_hex(avg_h, 0.075, 0.18)
    bg_surface = hls_to_hex(avg_h, 0.115, 0.19)
    bg_elevated = hls_to_hex(avg_h, 0.155, 0.20)
    bg_hover = hls_to_hex(avg_h, 0.200, 0.22)
    bg_active = hls_to_hex(avg_h, 0.245, 0.24)
    border_subtle = hls_to_hex(avg_h, 0.205, 0.22)
    border_focus = hls_to_hex(avg_h, 0.300, 0.26)

    return {
        "mode": "dynamic",
        "bgBase": bg_base,
        "bgSurface": bg_surface,
        "bgElevated": bg_elevated,
        "bgHover": bg_hover,
        "bgActive": bg_active,
        "borderSubtle": border_subtle,
        "borderFocus": border_focus,
        "textPrimary": "#f2f4f8",
        "textSecondary": "#c4cad6",
        "textMuted": "#858e9e",
        "accent": accent,
        "accentSoft": accent_soft,
        "accentCyan": accent_cyan,
        "borderActiveRgba": f"rgba({accent[1:]}ee)",
        "borderActiveEndRgba": f"rgba({accent_dim[1:]}cc)",
        "borderInactiveRgba": f"rgba({border_subtle[1:]}cc)",
    }


def write_ulauncher_theme(p: dict) -> None:
    ULAUNCHER_THEME_DIR.mkdir(parents=True, exist_ok=True)
    manifest = {
        "manifest_version": "1",
        "name": "Graphite-Dark",
        "display_name": "Graphite Studio Dark",
        "extend_theme": "dark",
        "css_file": "theme.css",
        "css_file_gtk_3.20+": "theme-gtk-3.20.css",
        "matched_text_hl_colors": {
            "when_selected": p["accent"],
            "when_not_selected": p["accent"],
        },
    }
    qc.write_text(ULAUNCHER_THEME_DIR / "manifest.json", json.dumps(manifest, indent=2) + "\n")

    css = f"""/* Graphite Studio Dark - Ulauncher Theme (Synced via theme-sync.py) */
@define-color bg_color {p['bgBase']};
@define-color surface_color {p['bgSurface']};
@define-color selected_bg {p['accentSoft']};
@define-color border_color {p['borderFocus']};
@define-color accent_color {p['accent']};
@define-color text_primary {p['textPrimary']};
@define-color text_secondary {p['textSecondary']};
@define-color text_muted {p['textMuted']};

window,
.window-frame,
decoration {{
    box-shadow: none;
    background: transparent;
    margin: 0;
}}

.app {{
    background-color: alpha(@bg_color, 0.96);
    border: 1px solid @border_color;
    border-radius: 16px;
    padding: 10px 12px;
    margin: -20px;
    box-shadow: none;
}}

.input {{
    color: @text_primary;
    background-color: @surface_color;
    border: 1px solid alpha(@border_color, 0.75);
    border-radius: 10px;
    padding: 8px 14px;
    margin: 4px 6px 8px 6px;
    font-family: "Adwaita Sans";
    font-size: 145%;
    font-weight: 600;
    caret-color: @accent_color;
}}

.input *:selected,
.input *:focus,
*:selected:focus {{
    background-color: alpha(@accent_color, 0.32);
    color: @text_primary;
}}

.item-box {{
    border-radius: 10px;
    padding: 6px 10px;
    margin: 2px 6px;
    border: 1px solid transparent;
}}

.selected.item-box {{
    background-color: @selected_bg;
    border: 1px solid alpha(@accent_color, 0.65);
    border-radius: 10px;
}}

.item-name {{
    color: @text_primary;
    font-family: "Adwaita Sans";
    font-size: 112%;
    font-weight: 600;
}}

.selected.item-box .item-name {{
    color: @text_primary;
    font-weight: 700;
}}

.item-text {{
    color: @text_secondary;
    font-family: "Adwaita Sans";
    font-size: 92%;
}}

.selected.item-box .item-text {{
    color: @text_primary;
}}

.item-shortcut {{
    color: @accent_color;
    font-family: "JetBrainsMono Nerd Font";
    font-size: 95%;
    font-weight: 600;
    text-shadow: none;
}}

.selected.item-box .item-shortcut {{
    color: @accent_color;
    text-shadow: none;
}}

.prefs-btn {{
    border-radius: 8px;
    opacity: 0.65;
}}

.prefs-btn * {{
    box-shadow: none;
}}

.prefs-btn:hover {{
    background-color: @surface_color;
    opacity: 1.0;
}}

.no-window-shadow {{
    margin: -20px;
}}
"""
    qc.write_text(ULAUNCHER_THEME_DIR / "theme.css", css)
    qc.write_text(ULAUNCHER_THEME_DIR / "theme-gtk-3.20.css",
        f'@import url("theme.css");\n.input {{ caret-color: {p["accent"]}; }}\n.selected.item-box {{ border: 1px solid alpha({p["accent"]}, 0.65); }}\n'
    )


def _hex_rgba(hex_col: str, alpha: str = "ff") -> str:
    clean = (hex_col or "#7aa2f7").lstrip("#")
    return f"rgba({clean}{alpha})"


def write_hyprlock_bg_cache(img_path: Path) -> None:
    """Pre-bakes a fast 1080p JPEG background (with subtle editorial blur + dim) so hyprlock opens in ~50 ms."""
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
            im = im.filter(ImageFilter.GaussianBlur(radius=1.8))
            im = ImageEnhance.Brightness(im).enhance(0.80)
            im = ImageEnhance.Contrast(im).enhance(1.04)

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


def write_hyprlock_theme(p: dict, img_path: Path = WALLPAPER_PATH) -> None:
    HYPRLOCK_COLORS_PATH.parent.mkdir(parents=True, exist_ok=True)
    conf = (
        "# Auto-generated by quickshell/theme-sync.py — do not edit by hand\n"
        f"$accent = {_hex_rgba(p['accent'], 'ff')}\n"
        f"$accent_soft = {_hex_rgba(p['accentSoft'], 'cc')}\n"
        f"$accent_cyan = {_hex_rgba(p['accentCyan'], 'ee')}\n"
        f"$bg_base = {_hex_rgba(p['bgBase'], 'ee')}\n"
        f"$bg_surface = {_hex_rgba(p['bgSurface'], 'cc')}\n"
        f"$border_subtle = {_hex_rgba(p['borderSubtle'], 'aa')}\n"
        f"$border_focus = {_hex_rgba(p['borderFocus'], 'dd')}\n"
        f"$text_primary = {_hex_rgba(p['textPrimary'], 'fa')}\n"
        f"$text_secondary = {_hex_rgba(p['textSecondary'], 'dd')}\n"
        f"$text_muted = {_hex_rgba(p['textMuted'], 'cc')}\n"
        f"$accent_hex = ##{p['accent'].lstrip('#')}\n"
        f"$text_primary_hex = ##{p['textPrimary'].lstrip('#')}\n"
        f"$text_secondary_hex = ##{p['textSecondary'].lstrip('#')}\n"
        "$danger = rgba(f7768eff)\n"
        "$warning = rgba(e0af68ff)\n"
        "$success = rgba(73dacaff)\n"
    )
    qc.write_text(HYPRLOCK_COLORS_PATH, conf)
    write_hyprlock_bg_cache(img_path)


def apply_hyprland_borders(p: dict) -> None:
    lua_code = (
        f'hl.config({{ general = {{ col = {{ '
        f'active_border = {{ colors = {{ "{p["borderActiveRgba"]}", "{p["borderActiveEndRgba"]}" }}, angle = 45 }}, '
        f'inactive_border = "{p["borderInactiveRgba"]}" '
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
