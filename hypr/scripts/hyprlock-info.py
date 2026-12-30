#!/usr/bin/env python3
"""Draws the cards of the lock screen: what is playing and the batteries of PC and phone.

hyprlock-fast.sh collects the state, passes it on stdin and starts this in the background,
only when there is no finished picture for that state.
"""

from __future__ import annotations

import base64
import fcntl
import hashlib
import http.client
import io
import ipaddress
import json
import math
import os
import re
import socket
import ssl
import sys
import tempfile
import urllib.parse
from pathlib import Path

HOME = Path.home()
RUNTIME = Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}")
SHELL_DIR = HOME / ".config" / "quickshell"
PALETTE_PATH = SHELL_DIR / "palette.json"
ART_DIR = RUNTIME / "hyprlock-art"
EMPTY_PNG = ART_DIR / "empty.png"

_DEFAULT_COLORS = {
    "primary": "#c2c1ff",
    "onPrimary": "#2a2a60",
    "tertiary": "#e9b9d2",
    "error": "#ffb4ab",
    "outlineVariant": "#47464f",
    "surfaceContainerHigh": "#2a292f",
    "onSurface": "#e4e1e9",
    "onSurfaceVariant": "#c8c5d0",
}

# 1x1 transparent PNG so hyprlock's image widget stays invisible while there is nothing to show
_TRANSPARENT_1X1 = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="
)


_HEX_COLOR_RE = re.compile(r"^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$")


def _palette() -> dict[str, str]:
    pal = dict(_DEFAULT_COLORS)
    try:
        data = json.loads(PALETTE_PATH.read_text(encoding="utf-8"))
        if isinstance(data, dict):
            for k in _DEFAULT_COLORS:
                if isinstance(data.get(k), str) and _HEX_COLOR_RE.fullmatch(data[k].strip()):
                    pal[k] = data[k].strip()
    except (OSError, ValueError):
        pass
    return pal


def _ensure_empty_png() -> Path:
    ART_DIR.mkdir(parents=True, exist_ok=True)
    try:
        os.chmod(ART_DIR, 0o700)
    except OSError:
        pass
    if not EMPTY_PNG.is_file():
        EMPTY_PNG.write_bytes(_TRANSPARENT_1X1)
    return EMPTY_PNG


def _public_address(url: str) -> str:
    """Address to load a cover from, "" if the link is not https or leads to this computer or network."""
    try:
        parsed = urllib.parse.urlparse(url)
        port = parsed.port or 443
    except ValueError:
        return ""
    if parsed.scheme != "https" or not parsed.hostname or not (1 <= port <= 65535):
        return ""
    host = parsed.hostname.strip().lower()
    if host in ("localhost", "localhost.localdomain") or host.endswith(".local"):
        return ""
    try:
        infos = socket.getaddrinfo(host, port, type=socket.SOCK_STREAM)
    except OSError:
        return ""
    first = ""
    for info in infos:
        addr_str = info[4][0].split("%")[0]
        try:
            ip = ipaddress.ip_address(addr_str)
        except ValueError:
            return ""
        if isinstance(ip, ipaddress.IPv6Address) and ip.ipv4_mapped is not None:
            ip = ip.ipv4_mapped
        if not ip.is_global or ip.is_multicast or ip.is_reserved:
            return ""
        first = first or str(ip)
    return first


def _load(url: str, address: str) -> bytes:
    """Connects to the address that was checked. Asking for the name again could give another one."""
    parsed = urllib.parse.urlparse(url)
    context = ssl.create_default_context()

    class Pinned(http.client.HTTPSConnection):
        def connect(self) -> None:
            raw = socket.create_connection((address, self.port), self.timeout)
            try:
                self.sock = context.wrap_socket(raw, server_hostname=parsed.hostname)
            except BaseException:
                raw.close()
                raise

    conn = Pinned(parsed.hostname, parsed.port or 443, timeout=3.0, context=context)
    try:
        conn.request("GET", (parsed.path or "/") + (f"?{parsed.query}" if parsed.query else ""), headers={"User-Agent": "HyprLink-Lock"})
        resp = conn.getresponse()
        return resp.read(6 * 1024 * 1024) if resp.status == 200 else b""  # a redirect could lead anywhere
    finally:
        conn.close()


_TMP_ART_PREFIXES = (
    ".com.google.Chrome",
    ".org.chromium.Chromium",
    ".com.brave.Browser",
    ".com.vivaldi.Vivaldi",
    ".com.opera.",
    ".com.microsoft.Edge",
    "firefox-mpris",
    "zen-mpris",
    "chromium-mpris",
    "plasma-browser-integration",
    "mpris-",
)


def _is_safe_local_art_path(path: Path) -> bool:
    """Restricts file:// MPRIS art reads to user cache/runtime/browser-MPRIS dirs while excluding private HyprLink/AI dirs."""
    try:
        if path.is_symlink():
            return False
        resolved = path.resolve(strict=True)
        st = os.stat(resolved, follow_symlinks=False)
    except OSError:
        return False
    if st.st_uid != os.getuid():
        return False

    tmp_root = Path(tempfile.gettempdir()).resolve()
    if resolved.parent == tmp_root and resolved.name.startswith(_TMP_ART_PREFIXES):
        return True
    if resolved.is_relative_to(tmp_root):
        rel_tmp = resolved.relative_to(tmp_root).parts
        if len(rel_tmp) >= 2 and rel_tmp[0] in ("firefox-mpris", "zen-mpris", "chromium-mpris", "media-art"):
            return True

    for browser_dir in (HOME / ".mozilla", HOME / ".zen"):
        try:
            broot = browser_dir.resolve()
        except OSError:
            continue
        if resolved.is_relative_to(broot) and "firefox-mpris" in resolved.relative_to(broot).parts[:-1]:
            return True

    allowed_roots = (
        (HOME / ".cache").resolve(),
        RUNTIME.resolve(),
    )
    blocked_roots = (
        (RUNTIME / "quickshell-ai").resolve(),
        (RUNTIME / "hyprlink").resolve(),
        (HOME / ".cache" / "quickshell-ai").resolve(),
        (HOME / ".cache" / "hyprlink").resolve(),
    )
    if any(resolved == blk or blk in resolved.parents for blk in blocked_roots):
        return False
    return any(resolved == root or root in resolved.parents for root in allowed_roots)


def _fetch_art_bytes(art_url: str) -> bytes:
    try:
        if art_url.startswith("file://"):
            src = Path(urllib.parse.unquote(art_url[7:]))
            if _is_safe_local_art_path(src) and src.is_file() and src.stat().st_size <= 8 * 1024 * 1024:
                return src.read_bytes()
            return b""
        address = _public_address(art_url)
        if address:
            return _load(art_url, address)
    except Exception:
        return b""
    return b""


def _open_cover(art_url: str, size: int):
    """The cover as a square picture, or None. Pictures that do not decode are dropped."""
    from PIL import Image

    raw = _fetch_art_bytes(art_url) if art_url else b""
    if not raw:
        return None
    try:
        with Image.open(io.BytesIO(raw)) as im:
            im.verify()
        with Image.open(io.BytesIO(raw)) as im:
            im = im.convert("RGB")
            side = min(im.width, im.height)
            left, top = (im.width - side) // 2, (im.height - side) // 2
            return im.crop((left, top, left + side, top + side)).resize((size, size), Image.Resampling.LANCZOS)
    except Exception:
        return None


def _font(size: int, weight: int, roundness: int):
    from PIL import ImageFont

    font = ImageFont.truetype(str(SHELL_DIR / "fonts" / "GoogleSansFlex.ttf"), size)
    values = {b"Optical Size": max(12, min(36, size // 2)), b"Weight": weight, b"Roundness": roundness}
    font.set_variation_by_axes([values.get(axis["name"], axis["default"]) for axis in font.get_variation_axes()])
    return font


def _fit(draw, text: str, font, width: int) -> str:
    text = " ".join(text.split())
    if draw.textlength(text, font=font) <= width:
        return text
    while text and draw.textlength(text + "…", font=font) > width:
        text = text[:-1]
    return text.rstrip() + "…"


def _rounded(size: tuple[int, int], *radii: int):
    """Mask with smooth corners (drawn four times as large): one radius, or one for each corner
    clockwise from the top left."""
    from PIL import Image, ImageDraw

    if len(radii) == 1:
        radii = radii * 4
    width, height = size[0] * 4, size[1] * 4
    big = Image.new("L", (width, height), 255)
    for radius, right, bottom in zip(radii, (0, 1, 1, 0), (0, 0, 1, 1)):
        side = radius * 4
        corner = Image.new("L", (side, side), 0)
        x, y = -side * right, -side * bottom
        ImageDraw.Draw(corner).ellipse((x, y, x + 2 * side - 1, y + 2 * side - 1), fill=255)
        big.paste(corner, ((width - side) * right, (height - side) * bottom))
    return big.resize(size, Image.Resampling.LANCZOS)


# Glyphs of the font "HyprLink Icons" (names: quickshell/ui/Icons.js)
ICON_PC, ICON_PHONE, ICON_BOLT = "\U0000f69f", "\U000f019b", "\U0000f5ca"


def _icon(glyph: str, side: int, color: str):
    """An icon whose longer side is exactly `side`: in the font, some fill their box more than others."""
    from PIL import Image, ImageDraw, ImageFont

    font = ImageFont.truetype(str(SHELL_DIR / "fonts" / "HyprLinkIcons.otf"), side * 4)
    mask = Image.new("L", (side * 8, side * 8), 0)
    ImageDraw.Draw(mask).text((side * 4, side * 4), glyph, font=font, fill=255, anchor="mm")
    mask = mask.crop(mask.getbbox())
    scale = side / max(mask.size)
    mask = mask.resize((max(1, round(mask.width * scale)), max(1, round(mask.height * scale))), Image.Resampling.LANCZOS)
    icon = Image.new("RGBA", mask.size, color)
    icon.putalpha(mask)
    return icon


def _paste_centred(card, icon, x: int, y: int) -> None:
    card.paste(icon, (x - icon.width // 2, y - icon.height // 2), icon)


def _draw_ring(card, x: int, y: int, percent: int, color: str, track: str) -> None:
    from PIL import Image, ImageDraw

    radius, line, k = 48, 10, 4
    side = 2 * radius * k
    ring = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    draw = ImageDraw.Draw(ring)
    draw.arc((0, 0, side - 1, side - 1), 0, 360, fill=track, width=line * k)
    end = -90 + 3.6 * percent
    if percent > 0:
        draw.arc((0, 0, side - 1, side - 1), -90, end, fill=color, width=line * k)
        reach, cap = (radius - line / 2) * k, line * k / 2
        for angle in (-90, end):
            cx, cy = side / 2 + reach * math.cos(math.radians(angle)), side / 2 + reach * math.sin(math.radians(angle))
            draw.ellipse((cx - cap, cy - cap, cx + cap, cy + cap), fill=color)
    _paste_centred(card, ring.resize((2 * radius, 2 * radius), Image.Resampling.LANCZOS), x, y)


# Everything is drawn in twice the size it is shown in.
WIDTH, HEIGHT = 1120, 336
MEDIA_HEIGHT, GAP, TILE_HEIGHT = 184, 8, 144
OUTER, INNER = 56, 16


def _draw_media(card, pal: dict[str, str], media: tuple[str, str, str, str], bottom: int, alone: bool) -> None:
    from PIL import Image, ImageDraw

    status, title, artist, art_url = media
    top, middle = bottom - MEDIA_HEIGHT, bottom - MEDIA_HEIGHT // 2
    low = OUTER if alone else INNER
    card.paste(Image.new("RGB", (WIDTH, MEDIA_HEIGHT), pal["surfaceContainerHigh"]), (0, top), _rounded((WIDTH, MEDIA_HEIGHT), OUTER, OUTER, low, low))
    draw = ImageDraw.Draw(card)

    pad, side = 24, 136
    left = pad + 20
    cover = _open_cover(art_url, side)
    if cover:
        card.paste(cover, (pad, top + pad), _rounded((side, side), 36))
        left = pad + side + 32

    # Pause while it plays, play while it is paused: the same button as in the shell
    half = 48
    x, y = WIDTH - 40 - half, middle
    card.paste(Image.new("RGB", (half * 2, half * 2), pal["primary"]), (x - half, y - half), _rounded((half * 2, half * 2), 32 if status == "Playing" else half))
    if status == "Playing":
        for dx in (-14, 14):
            draw.rounded_rectangle((x + dx - 6, y - 20, x + dx + 6, y + 20), 4, fill=pal["onPrimary"])
    else:
        draw.polygon([(x - 14, y - 22), (x + 22, y), (x - 14, y + 22)], fill=pal["onPrimary"])

    room = x - half - 28 - left
    big, small = _font(38, 620, 100), _font(31, 450, 0)
    if artist:
        draw.text((left, middle - 8), _fit(draw, title, big, room), font=big, fill=pal["onSurface"], anchor="ls")
        draw.text((left, middle + 38), _fit(draw, artist, small, room), font=small, fill=pal["onSurfaceVariant"], anchor="ls")
    else:
        draw.text((left, middle), _fit(draw, title, big, room), font=big, fill=pal["onSurface"], anchor="lm")


def _draw_batteries(card, pal: dict[str, str], batteries: list[tuple[str, str, int, bool]], below_media: bool) -> None:
    from PIL import Image, ImageDraw

    draw = ImageDraw.Draw(card)
    top, middle = HEIGHT - TILE_HEIGHT, HEIGHT - TILE_HEIGHT // 2
    width = (WIDTH - GAP * (len(batteries) - 1)) // len(batteries)
    high = INNER if below_media else OUTER
    for i, (glyph, name, percent, charging) in enumerate(batteries):
        first, last = i == 0, i == len(batteries) - 1
        left = i * (width + GAP)
        corners = (high if first else INNER, high if last else INNER, OUTER if last else INNER, OUTER if first else INNER)
        card.paste(Image.new("RGB", (width, TILE_HEIGHT), pal["surfaceContainerHigh"]), (left, top), _rounded((width, TILE_HEIGHT), *corners))
        low = percent <= 15 and not charging
        _draw_ring(card, left + 84, middle, percent, pal["error"] if low else pal["tertiary"] if i else pal["primary"], pal["outlineVariant"])
        _paste_centred(card, _icon(glyph, 42, pal["onSurface"]), left + 84, middle)
        big, small = _font(42, 680, 100), _font(29, 480, 0)
        value = f"{percent}%"
        draw.text((left + 160, middle - 10), _fit(draw, name, small, width - 200), font=small, fill=pal["onSurfaceVariant"], anchor="ls")
        draw.text((left + 160, middle + 38), value, font=big, fill=pal["error"] if low else pal["onSurface"], anchor="ls")
        if charging:
            _paste_centred(card, _icon(ICON_BOLT, 32, pal["onSurface"]), left + 160 + round(draw.textlength(value, font=big)) + 26, middle + 23)


def _percent(raw: str) -> int | None:
    return int(raw) if raw.isascii() and raw.isdigit() and int(raw) <= 100 else None


def draw_cards(state: list[str]):
    """The picture for one state of hyprlock-fast.sh. What is missing leaves its place empty."""
    from PIL import Image

    status, title, artist, art_url, pc, pc_charging, phone_name, phone, phone_charging, language = (state + [""] * 10)[:10]
    this_pc, a_phone = ("Dieser PC", "Handy") if language == "de" else ("This PC", "Phone")
    pal = _palette()
    batteries = []
    if (percent := _percent(pc)) is not None:
        batteries.append((ICON_PC, this_pc, percent, pc_charging == "1"))
    if (percent := _percent(phone)) is not None:
        batteries.append((ICON_PHONE, phone_name or a_phone, percent, phone_charging == "1"))

    card = Image.new("RGBA", (WIDTH, HEIGHT), (0, 0, 0, 0))
    playing = status in ("Playing", "Paused") and bool(title)
    if playing:
        _draw_media(card, pal, (status, title, artist, art_url), HEIGHT - (TILE_HEIGHT + GAP if batteries else 0), not batteries)
    if batteries:
        _draw_batteries(card, pal, batteries, playing)
    return card


def cmd_cards(raw: str) -> str:
    """Draws the cards for the state in `raw`; hyprlock-fast.sh looks for a file with the hash of the same text."""
    empty = _ensure_empty_png()
    target = ART_DIR / f"{hashlib.sha256(raw.encode('utf-8', 'surrogateescape')).hexdigest()[:16]}.png"
    # The helper asks every second, but a slow cover must not be fetched twice
    with open(ART_DIR / ".drawing", "w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            return str(empty)
        if target.is_file():
            return str(target)
        try:
            card = draw_cards(raw.rstrip("\n").split("\n"))
            fd, tmp_name = tempfile.mkstemp(prefix=f".{target.name}.", suffix=".tmp", dir=str(ART_DIR))
            try:
                os.fchmod(fd, 0o600)
                with os.fdopen(fd, "wb") as fh:
                    card.save(fh, format="PNG")
                os.replace(tmp_name, target)
            except BaseException:
                Path(tmp_name).unlink(missing_ok=True)
                raise
        except Exception as exc:
            print(f"hyprlock-info: no cards: {exc}", file=sys.stderr)
            return str(empty)

    cards = sorted((p for p in ART_DIR.glob("*.png") if p.name != "empty.png" and not p.is_symlink()), key=lambda p: p.stat().st_mtime, reverse=True)
    for old in cards[12:]:
        old.unlink(missing_ok=True)
    return str(target)


if __name__ == "__main__":
    print(cmd_cards(sys.stdin.buffer.read().decode("utf-8", "surrogateescape")))
