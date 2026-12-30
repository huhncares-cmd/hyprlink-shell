#!/usr/bin/env python3
"""Multi-Account Google Calendar & iCal Backend for Quickshell.

Supports:
1. Multiple Google Calendar accounts via Google's Secret/Public iCal (.ics) URLs.
2. Multiple Google Calendar accounts via Google OAuth2 (Calendar API v3).
3. Local calendar events (Evolution Data Server + Quickshell local events).
"""

from __future__ import annotations

import argparse
import base64
import concurrent.futures
import contextlib
import datetime as dt
import fcntl
import hashlib
import hmac
import html
import http.server
import json
import os
import re
import secrets
import shutil
import subprocess
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import calendar_ics as ics  # noqa: E402
import qs_common as qc  # noqa: E402

HOME = qc.HOME
CONFIG_PATH = qc.DATA_DIR / "calendar-config.json"
OAUTH_CLIENT_PATH = qc.DATA_DIR / "google-oauth-client.json"
LOCAL_ICS_PATH = qc.DATA_DIR / "local-calendar.ics"
EVOLUTION_ICS_PATH = HOME / ".local" / "share" / "evolution" / "calendar" / "system" / "calendar.ics"
CACHE_PATH = qc.RUNTIME_DIR / "calendar-cache.json"

ACCOUNT_COLORS = ["#7aa2f7", "#7dcfff", "#73daca", "#e0af68", "#f7768e", "#bb9af7"]

GOOGLE_AUTH_URL = "https://accounts.google.com/o/oauth2/v2/auth"
GOOGLE_TOKEN_URL = "https://oauth2.googleapis.com/token"
GOOGLE_CAL_API = "https://www.googleapis.com/calendar/v3"
GOOGLE_USERINFO_URL = "https://www.googleapis.com/oauth2/v2/userinfo"
GOOGLE_SCOPES = "https://www.googleapis.com/auth/calendar.readonly https://www.googleapis.com/auth/userinfo.email"


def _local_account_default() -> dict:
    return {"id": "local-default", "label": "Local Calendar", "type": "local", "color": "#73daca", "enabled": True}


class DamagedConfig(RuntimeError):
    """The account file exists but cannot be read, and there is no copy of it."""


def _backup_path() -> Path:
    return CONFIG_PATH.with_name(f"{CONFIG_PATH.name}.bak")


def _stored_config() -> tuple[dict, bool]:
    """(accounts as saved, damaged). A damaged file must not look like "no accounts yet"."""
    if not CONFIG_PATH.exists():
        return {}, False
    data = qc.read_json(CONFIG_PATH, None)
    if isinstance(data, dict):
        if qc.read_json(_backup_path(), None) != data:
            with contextlib.suppress(OSError):
                qc.write_json(_backup_path(), data, indent=2)
        return data, False
    data = qc.read_json(_backup_path(), None)
    if not isinstance(data, dict):
        raise DamagedConfig(qc.tr("{file} is damaged. Repair or delete it to use your calendars again.", file=str(CONFIG_PATH)))
    return data, True


def load_config() -> dict:
    cfg = {"accounts": [_local_account_default()], "oauth_client": {"client_id": "", "client_secret": ""}}
    loaded, _damaged = _stored_config()
    if loaded:
        if isinstance(loaded.get("accounts"), list):
            cfg["accounts"] = loaded["accounts"]
        if isinstance(loaded.get("oauth_client"), dict):
            cfg["oauth_client"].update(loaded["oauth_client"])

    if not cfg["oauth_client"].get("client_id") and os.environ.get("GOOGLE_OAUTH_CLIENT_ID"):
        cfg["oauth_client"]["client_id"] = os.environ["GOOGLE_OAUTH_CLIENT_ID"].strip()
        cfg["oauth_client"]["client_secret"] = os.environ.get("GOOGLE_OAUTH_CLIENT_SECRET", "").strip()
    if OAUTH_CLIENT_PATH.exists() and not cfg["oauth_client"].get("client_id"):
        raw = qc.read_json(OAUTH_CLIENT_PATH, {})
        if isinstance(raw, dict):
            block = raw.get("installed") or raw.get("web") or raw
            if isinstance(block, dict) and block.get("client_id"):
                cfg["oauth_client"]["client_id"] = block["client_id"]
                cfg["oauth_client"]["client_secret"] = block.get("client_secret", "")

    if not any(a.get("type") == "local" for a in cfg["accounts"]):
        cfg["accounts"].append(_local_account_default())
    return cfg


def update_config(change) -> dict:
    """Applies `change(cfg)` to what is saved right now. Several calls of this script can run at once,
    and one of them may have waited for the network in between."""
    qc.private_dir(CONFIG_PATH.parent)
    with open(CONFIG_PATH.with_name(f".{CONFIG_PATH.name}.lock"), "w", encoding="utf-8") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        _stored, damaged = _stored_config()
        cfg = load_config()
        change(cfg)
        if damaged:
            shutil.copy2(CONFIG_PATH, CONFIG_PATH.with_name(f"{CONFIG_PATH.name}.broken-{time.strftime('%Y%m%d-%H%M%S')}"))
        qc.write_json(CONFIG_PATH, cfg, indent=2)
        qc.write_json(_backup_path(), cfg, indent=2)
    return cfg


def _keep_tokens(cfg: dict, accounts: list[dict]) -> None:
    """Takes over refreshed sign-ins, and nothing else: accounts may have changed meanwhile."""
    fresh = {a.get("id"): a for a in accounts if a.get("access_token")}
    for account in cfg["accounts"]:
        if new := fresh.get(account.get("id")):
            account.update(access_token=new["access_token"], expires_at=new.get("expires_at", 0))


def pick_next_color(accounts: list) -> str:
    used = {a.get("color") for a in accounts}
    return next((c for c in ACCOUNT_COLORS if c not in used), ACCOUNT_COLORS[len(accounts) % len(ACCOUNT_COLORS)])


# ---------------------------------------------------------------------------
# Google OAuth2 Multi-Account Support (Calendar API v3)
# ---------------------------------------------------------------------------
_MAX_HTTP_BYTES = 5 * 1024 * 1024


def _post_form_json(url: str, fields: dict[str, str], timeout: int = 15) -> dict:
    req = urllib.request.Request(
        url,
        data=urllib.parse.urlencode(fields).encode(),
        headers={"Content-Type": "application/x-www-form-urlencoded"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read(_MAX_HTTP_BYTES).decode("utf-8"))


def _get_json(url: str, headers: dict[str, str], timeout: int = 15) -> dict:
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read(_MAX_HTTP_BYTES).decode("utf-8"))


def _refresh_google_access_token(account: dict, oauth_client: dict) -> str:
    now = time.time()
    if account.get("access_token") and account.get("expires_at", 0) > now + 60:
        return account["access_token"]

    client_id = (account.get("client_id") or oauth_client.get("client_id") or "").strip()
    client_secret = (account.get("client_secret") or oauth_client.get("client_secret") or "").strip()
    refresh_token = (account.get("refresh_token") or "").strip()
    if not (client_id and refresh_token):
        raise RuntimeError(qc.tr("Missing OAuth credentials for {name}", name=account.get("label")))

    payload = _post_form_json(
        GOOGLE_TOKEN_URL,
        {"client_id": client_id, "client_secret": client_secret, "refresh_token": refresh_token, "grant_type": "refresh_token"},
    )
    account["access_token"] = payload["access_token"]
    account["expires_at"] = now + int(payload.get("expires_in", 3600))
    return account["access_token"]


def _parse_google_item_times(item: dict) -> tuple[dt.datetime, dt.datetime, bool] | None:
    start_obj = item.get("start") or {}
    end_obj = item.get("end") or {}
    try:
        if "date" in start_obj:
            d0 = dt.date.fromisoformat(start_obj["date"])
            d1 = dt.date.fromisoformat(end_obj.get("date", start_obj["date"]))
            return (
                dt.datetime(d0.year, d0.month, d0.day, 0, 0, tzinfo=ics.LOCAL_TZ),
                dt.datetime(d1.year, d1.month, d1.day, 0, 0, tzinfo=ics.LOCAL_TZ),
                True,
            )
        s_dt = dt.datetime.fromisoformat(start_obj["dateTime"].replace("Z", "+00:00")).astimezone(ics.LOCAL_TZ)
        e_raw = end_obj.get("dateTime") or start_obj["dateTime"]
        e_dt = dt.datetime.fromisoformat(e_raw.replace("Z", "+00:00")).astimezone(ics.LOCAL_TZ)
        return s_dt, e_dt, False
    except Exception:
        return None


def fetch_google_oauth_events(account: dict, oauth_client: dict, win_start: dt.datetime, win_end: dt.datetime) -> list[dict]:
    headers = {"Authorization": f"Bearer {_refresh_google_access_token(account, oauth_client)}"}
    cal_list = _get_json(f"{GOOGLE_CAL_API}/users/me/calendarList?minAccessRole=reader", headers).get("items") or []
    selected = [c for c in cal_list if c.get("selected", True) and not c.get("deleted")]
    if not selected:
        selected = [{"id": "primary", "summary": account.get("label", "Primary")}]

    events: list[dict] = []
    time_min = win_start.astimezone(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    time_max = win_end.astimezone(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

    for cal in selected[:8]:
        cal_id = urllib.parse.quote(cal["id"], safe="")
        url = (
            f"{GOOGLE_CAL_API}/calendars/{cal_id}/events"
            f"?singleEvents=true&orderBy=startTime&maxResults=250&timeMin={time_min}&timeMax={time_max}"
        )
        try:
            items = _get_json(url, headers).get("items") or []
        except Exception:
            continue

        cal_summary = (cal.get("summary") or "").strip()
        sub_label = account.get("label", "Google")
        if cal_summary and cal_summary != account.get("email") and not cal.get("primary"):
            sub_label = f"{sub_label} · {cal_summary}"
        sub_acc = dict(account, label=sub_label, color=cal.get("backgroundColor") or account.get("color", "#7aa2f7"))

        for item in items:
            if item.get("status") == "cancelled":
                continue
            times = _parse_google_item_times(item)
            if not times:
                continue
            s_dt, e_dt, all_day = times
            location = (item.get("location") or "").strip()
            desc = (item.get("description") or "").strip()
            meet_match = ics.MEET_LINK_RE.search(f"{location} {desc}")
            raw_link = item.get("hangoutLink") or (meet_match.group(0) if meet_match else "") or item.get("htmlLink") or ""
            link = ics.sanitize_event_url(raw_link)
            events.extend(
                ics.split_multiday_occurrence(
                    uid=item.get("id", secrets.token_hex(6)),
                    summary=(item.get("summary") or "(No title)").strip(),
                    description=desc,
                    location=location,
                    url=link,
                    occ_start=s_dt,
                    occ_end=e_dt,
                    is_all_day=all_day,
                    account=sub_acc,
                )
            )
    return events


def _pkce_pair() -> tuple[str, str]:
    verifier = secrets.token_urlsafe(64)
    digest = hashlib.sha256(verifier.encode("ascii")).digest()
    challenge = base64.urlsafe_b64encode(digest).rstrip(b"=").decode("ascii")
    return verifier, challenge


def _oauth_wait_for_code(client_id: str) -> tuple[str | None, str | None, str, str]:
    state_token = secrets.token_urlsafe(24)
    code_verifier, code_challenge = _pkce_pair()
    result_box: dict[str, str | None] = {"code": None, "error": None, "done": None}

    class CallbackHandler(http.server.BaseHTTPRequestHandler):
        def setup(self):
            self.request.settimeout(5.0)
            super().setup()

        def log_message(self, *_args):
            pass

        def do_GET(self):
            parsed = urllib.parse.urlparse(self.path)
            if parsed.path not in ("", "/"):
                self.send_response(404)
                self.send_header("Content-Length", "0")
                self.send_header("Cache-Control", "no-store")
                self.end_headers()
                return
            qs = urllib.parse.parse_qs(parsed.query)
            got_state = qs.get("state", [""])[0]
            if not got_state or not hmac.compare_digest(got_state, state_token):
                # Reject stray/CSRF requests without aborting the user's pending login flow
                ok = False
                msg = "Sign-in rejected (state mismatch)."
            elif "error" in qs:
                result_box["error"] = qs["error"][0]
                ok = False
                msg = f"Sign-in failed: {html.escape(str(result_box['error']))}"
                result_box["done"] = "1"
            elif "code" in qs:
                result_box["code"] = qs["code"][0]
                ok = True
                msg = "You can close this tab and return to Quickshell."
                result_box["done"] = "1"
            else:
                result_box["error"] = "Missing OAuth authorization code"
                ok = False
                msg = "Sign-in incomplete (missing authorization code)."
                result_box["done"] = "1"

            heading = "✓ Google Calendar Connected" if ok else "✕ Google Calendar Sign-In Failed"
            color = "#73daca" if ok else "#f7768e"
            body = (
                "<html><body style='font-family:sans-serif;background:#101216;color:#f2f4f8;"
                "display:flex;align-items:center;justify-content:center;height:100vh;margin:0'>"
                "<div style='background:#191d24;padding:28px 36px;border-radius:14px;border:1px solid #2b3240'>"
                f"<h2 style='margin-top:0;color:{color}'>{heading}</h2>"
                f"<p>{msg}</p></div></body></html>"
            ).encode("utf-8")
            self.send_response(200 if ok else 400)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Referrer-Policy", "no-referrer")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    server = http.server.HTTPServer(("127.0.0.1", 0), CallbackHandler)
    redirect_uri = f"http://127.0.0.1:{server.server_port}"
    auth_params = {
        "client_id": client_id,
        "redirect_uri": redirect_uri,
        "response_type": "code",
        "scope": GOOGLE_SCOPES,
        "access_type": "offline",
        "prompt": "consent select_account",
        "state": state_token,
        "code_challenge": code_challenge,
        "code_challenge_method": "S256",
    }
    subprocess.Popen(["xdg-open", f"{GOOGLE_AUTH_URL}?{urllib.parse.urlencode(auth_params)}"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    deadline = time.monotonic() + 180.0
    try:
        while result_box["done"] is None and time.monotonic() < deadline:
            server.timeout = max(0.5, min(5.0, deadline - time.monotonic()))
            server.handle_request()
    finally:
        server.server_close()
    return result_box["code"], result_box["error"], redirect_uri, code_verifier


def run_google_oauth_login() -> dict:
    """Runs an interactive loopback OAuth2 flow in the user's browser to add a Google Calendar account."""
    cfg = load_config()
    client_id = (cfg.get("oauth_client", {}).get("client_id") or "").strip()
    client_secret = (cfg.get("oauth_client", {}).get("client_secret") or "").strip()
    if not client_id:
        return {
            "ok": False,
            "error": qc.tr(
                "Enter an OAuth client ID and secret first. The iCal address of a calendar works without them."
            ),
        }

    code, err, redirect_uri, code_verifier = _oauth_wait_for_code(client_id)
    if err or not code:
        return {"ok": False, "error": err or qc.tr("OAuth sign-in timed out.")}

    tok = _post_form_json(
        GOOGLE_TOKEN_URL,
        {
            "code": code,
            "client_id": client_id,
            "client_secret": client_secret,
            "redirect_uri": redirect_uri,
            "code_verifier": code_verifier,
            "grant_type": "authorization_code",
        },
    )
    access_token = tok["access_token"]
    refresh_token = tok.get("refresh_token", "")
    expires_at = time.time() + int(tok.get("expires_in", 3600))

    email = "Google Account"
    try:
        email = _get_json(GOOGLE_USERINFO_URL, {"Authorization": f"Bearer {access_token}"}, timeout=10).get("email") or email
    except Exception:
        pass

    acc_id = f"google-oauth-{hashlib.md5(email.encode()).hexdigest()[:8]}"

    def add(cfg: dict) -> None:
        existing = next((a for a in cfg["accounts"] if a.get("id") == acc_id), None)
        if existing:
            existing.update({"access_token": access_token, "expires_at": expires_at, "enabled": True})
            if refresh_token:
                existing["refresh_token"] = refresh_token
            return
        cfg["accounts"].append(
            {
                "id": acc_id,
                "label": email,
                "email": email,
                "type": "google_oauth",
                "color": pick_next_color(cfg["accounts"]),
                "enabled": True,
                "access_token": access_token,
                "refresh_token": refresh_token,
                "expires_at": expires_at,
            }
        )

    update_config(add)
    return {"ok": True, "email": email}


# ---------------------------------------------------------------------------
# Fetching & Syncing Across All Configured Accounts
# ---------------------------------------------------------------------------
def _resolve_public_https(url: str) -> tuple[urllib.parse.ParseResult, str, int]:
    """Validates an https:// URL and returns (parsed, pinned public IP, port).

    Every resolved address must be globally routable; the first one is returned so the caller
    connects to exactly the address that was checked (no second DNS lookup -> no DNS rebinding).
    """
    import ipaddress
    import socket

    parsed = urllib.parse.urlparse(url)
    try:
        port = parsed.port or 443
    except ValueError as exc:
        raise ValueError(qc.tr("Invalid calendar URL port")) from exc
    host = (parsed.hostname or "").strip().lower()
    if parsed.scheme != "https" or not host or not (1 <= port <= 65535):
        raise ValueError(qc.tr("Calendar URL must use https:// with a valid host"))
    if host in ("localhost", "localhost.localdomain") or host.endswith((".local", ".localhost")):
        raise ValueError(qc.tr("Localhost calendar URLs are not allowed"))
    try:
        infos = socket.getaddrinfo(host, port, type=socket.SOCK_STREAM)
    except OSError as exc:
        raise ValueError(qc.tr("Could not resolve calendar host")) from exc
    if not infos:
        raise ValueError(qc.tr("Could not resolve calendar host"))
    pinned = ""
    for info in infos:
        addr_str = info[4][0].split("%")[0]
        try:
            ip = ipaddress.ip_address(addr_str)
        except ValueError as exc:
            raise ValueError(qc.tr("Invalid resolved IP address")) from exc
        if isinstance(ip, ipaddress.IPv6Address) and ip.ipv4_mapped is not None:
            ip = ip.ipv4_mapped
        if not ip.is_global or ip.is_multicast or ip.is_reserved:
            raise ValueError(qc.tr("Calendar URL must point to a public internet host"))
        pinned = pinned or str(ip)
    return parsed, pinned, port


def _validate_public_https_url(url: str) -> str:
    _resolve_public_https(url)
    return url


def _pinned_https_connection(host: str, ip: str, port: int, timeout: float):
    """HTTPSConnection that dials the pre-validated IP but verifies TLS and sends Host/SNI for `host`."""
    import http.client
    import socket
    import ssl

    ctx = ssl.create_default_context()

    class _Pinned(http.client.HTTPSConnection):
        def connect(self) -> None:
            raw = socket.create_connection((ip, self.port), self.timeout)
            try:
                self.sock = ctx.wrap_socket(raw, server_hostname=host)
            except Exception:
                raw.close()
                raise

    return _Pinned(host, port, timeout=timeout, context=ctx)


_MAX_REDIRECTS = 3


def _fetch_ical_url_or_path(url_or_path: str) -> str:
    source = url_or_path.strip()
    if source.startswith("webcal://"):
        source = "https://" + source[len("webcal://"):]
    if not source.startswith("https://"):
        raise ValueError(qc.tr("Calendar URL must use https:// (or webcal://)"))
    current = source
    for _ in range(_MAX_REDIRECTS + 1):
        parsed, ip, port = _resolve_public_https(current)
        path = (parsed.path or "/") + (f"?{parsed.query}" if parsed.query else "")
        conn = _pinned_https_connection(parsed.hostname or "", ip, port, timeout=15)
        try:
            conn.request("GET", path, headers={"User-Agent": "Quickshell-Calendar/1.0", "Accept-Encoding": "identity"})
            resp = conn.getresponse()
            if resp.status in (301, 302, 303, 307, 308):
                location = resp.getheader("Location") or ""
                if not location:
                    raise ValueError(qc.tr("Calendar redirect without Location header"))
                current = urllib.parse.urljoin(current, location)  # re-validated and re-pinned next round
                continue
            if resp.status != 200:
                raise ValueError(qc.tr("Calendar server returned HTTP {status}", status=resp.status))
            raw = resp.read(_MAX_HTTP_BYTES + 1)
            if len(raw) > _MAX_HTTP_BYTES:
                raise ValueError(qc.tr("Calendar feed exceeds 5 MiB limit"))
            return raw.decode("utf-8", errors="replace")
        finally:
            conn.close()
    raise ValueError(qc.tr("Too many calendar redirects"))


def _fetch_single_account(account: dict, oauth_client: dict, win_start: dt.datetime, win_end: dt.datetime) -> tuple[list[dict], str | None]:
    if not account.get("enabled", True):
        return [], None
    acc_type = account.get("type", "ical")
    try:
        if acc_type == "local":
            events: list[dict] = []
            for path in (LOCAL_ICS_PATH, EVOLUTION_ICS_PATH):
                if path.exists():
                    events.extend(ics.parse_ics_events(path.read_text(encoding="utf-8", errors="replace"), account, win_start, win_end))
            return events, None
        if acc_type == "google_oauth":
            return fetch_google_oauth_events(account, oauth_client, win_start, win_end), None
        return ics.parse_ics_events(_fetch_ical_url_or_path(account.get("ical_url", "")), account, win_start, win_end), None
    except Exception as exc:
        return [], f"{account.get('label', 'Account')}: {exc}"


def _public_accounts(accounts: list) -> list[dict]:
    hints = {"local": "Local System Calendar", "google_oauth": "Google OAuth2 (API v3)"}
    return [
        {
            "id": a.get("id", ""),
            "label": a.get("label", "Account"),
            "type": a.get("type", "ical"),
            "color": a.get("color", "#7aa2f7"),
            "enabled": bool(a.get("enabled", True)),
            "source_hint": hints.get(a.get("type", ""), "Google Calendar iCal (.ics)"),
        }
        for a in accounts
    ]


def sync_all_accounts(force_network: bool = True) -> dict:
    cfg = load_config()
    now = dt.datetime.now(ics.LOCAL_TZ)

    if not force_network and CACHE_PATH.exists():
        cached = qc.read_json(CACHE_PATH, None)
        if isinstance(cached, dict) and time.time() - cached.get("synced_at_epoch", 0) < 300:
            cached["accounts"] = _public_accounts(cfg["accounts"])
            cached["has_oauth_client"] = bool(cfg.get("oauth_client", {}).get("client_id"))
            return cached

    win_start = (now - dt.timedelta(days=45)).replace(hour=0, minute=0, second=0, microsecond=0)
    win_end = (now + dt.timedelta(days=75)).replace(hour=23, minute=59, second=59, microsecond=0)
    accounts = cfg.get("accounts", [])
    oauth_client = cfg.get("oauth_client", {})
    tokens = [a.get("access_token") for a in accounts]

    all_events: list[dict] = []
    errors: list[str] = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, min(6, len(accounts)))) as pool:
        futs = [pool.submit(_fetch_single_account, acc, oauth_client, win_start, win_end) for acc in accounts]
        for fut in concurrent.futures.as_completed(futs):
            evs, err = fut.result()
            all_events.extend(evs)
            if err:
                errors.append(err)

    if [a.get("access_token") for a in accounts] != tokens:
        update_config(lambda saved: _keep_tokens(saved, accounts))

    seen: set[tuple] = set()
    unique_events: list[dict] = []
    day_dots: dict[str, list[str]] = {}
    for ev in sorted(all_events, key=lambda x: (x["date"], 0 if x["all_day"] else 1, x["sort_ts"], x["title"])):
        key = (ev["account_id"], ev["uid"], ev["date"], ev["time_label"])
        if key in seen:
            continue
        seen.add(key)
        unique_events.append(ev)
        dots = day_dots.setdefault(ev["date"], [])
        if ev["color"] not in dots and len(dots) < 4:
            dots.append(ev["color"])

    payload = {
        "ok": len(errors) == 0,
        "synced_at": now.strftime("%H:%M"),
        "synced_at_epoch": time.time(),
        "today": now.strftime("%Y-%m-%d"),
        "accounts": _public_accounts(accounts),
        "has_oauth_client": bool(oauth_client.get("client_id")),
        "oauth_client_id": oauth_client.get("client_id", ""),
        "events": unique_events,
        "day_dots": day_dots,
        "errors": errors,
    }
    qc.write_json(qc.runtime_path(CACHE_PATH.name), payload)
    return payload


# ---------------------------------------------------------------------------
# CLI Interface
# ---------------------------------------------------------------------------
def _cmd_add_ical(raw_json: str) -> dict:
    data = json.loads(raw_json)
    url = (data.get("url") or "").strip()
    if not url:
        return {**sync_all_accounts(False), "ok": False, "errors": ["Please enter a Google Calendar iCal (.ics) URL."]}
    label = (data.get("label") or "").strip()
    if not label:
        match = re.search(r"/ical/([^/]+)/", urllib.parse.unquote(url))
        label = match.group(1) if match else "Google Account"
    acc_id = "ical-" + hashlib.md5(url.encode()).hexdigest()[:8]

    def add(cfg: dict) -> None:
        others = [a for a in cfg["accounts"] if a.get("id") != acc_id]
        color = data.get("color") or pick_next_color(others)
        cfg["accounts"] = [*others, {"id": acc_id, "label": label, "type": "ical", "ical_url": url, "color": color, "enabled": True}]

    update_config(add)
    return sync_all_accounts(True)


def _cmd_update_account(target_id: str, action: str) -> dict:
    target = target_id.strip()

    def change(cfg: dict) -> None:
        if action == "remove":
            cfg["accounts"] = [a for a in cfg["accounts"] if a.get("id") != target or a.get("type") == "local"]
            return
        for a in (a for a in cfg["accounts"] if a.get("id") == target):
            if action == "toggle":
                a["enabled"] = not bool(a.get("enabled", True))
            elif action == "color":
                cur = a.get("color", ACCOUNT_COLORS[0])
                idx = (ACCOUNT_COLORS.index(cur) + 1) % len(ACCOUNT_COLORS) if cur in ACCOUNT_COLORS else 0
                a["color"] = ACCOUNT_COLORS[idx]

    update_config(change)
    return sync_all_accounts(True)


def _read_secret_json_arg(arg_val: str) -> dict:
    """Reads JSON from HYPRLINK_PAYLOAD env / stdin when arg is '-', popping env immediately."""
    env_payload = os.environ.pop("HYPRLINK_PAYLOAD", None)
    if arg_val == "-":
        raw = env_payload if env_payload is not None else sys.stdin.read()
        return json.loads(raw or "{}")
    return json.loads(arg_val)


def main() -> None:
    parser = argparse.ArgumentParser(description="Quickshell Multi-Account Google Calendar Agent")
    parser.add_argument("--status", action="store_true", help="Return cached or live calendar state as JSON")
    parser.add_argument("--sync", action="store_true", help="Force network sync across all accounts")
    parser.add_argument("--add-ical", type=str, help="JSON or '-' (stdin/env) {'label': '...', 'url': '...', 'color': '...'}")
    parser.add_argument("--remove-account", type=str, help="Account ID to remove")
    parser.add_argument("--toggle-account", type=str, help="Account ID to enable/disable")
    parser.add_argument("--cycle-color", type=str, help="Account ID to cycle accent color")
    parser.add_argument("--save-oauth-client", type=str, help="JSON or '-' (stdin/env) {'client_id': '...', 'client_secret': '...'}")
    parser.add_argument("--oauth-login", action="store_true", help="Interactive Google OAuth2 browser sign-in")
    parser.add_argument("--add-event", type=str, help="JSON {'title': '...', 'date': 'YYYY-MM-DD', 'start': 'HH:MM', 'end': 'HH:MM', 'location': '...'}")
    parser.add_argument("--delete-event", type=str, help="Event UID to delete from local calendar")
    args = parser.parse_args()

    qc.migrate_legacy_files()
    try:
        result = _run(args)
    except DamagedConfig as exc:
        result = {"ok": False, "accounts": [], "events": [], "day_dots": {}, "errors": [str(exc)]}
    print(json.dumps(result, ensure_ascii=False))


def _run(args: argparse.Namespace) -> dict:
    if args.save_oauth_client:
        data = _read_secret_json_arg(args.save_oauth_client)
        client = {key: (data.get(key) or "").strip() for key in ("client_id", "client_secret")}
        update_config(lambda cfg: cfg["oauth_client"].update(client))
        if not args.oauth_login:
            return sync_all_accounts(False)

    if args.add_ical:
        result = _cmd_add_ical(json.dumps(_read_secret_json_arg(args.add_ical)))
    elif args.remove_account:
        result = _cmd_update_account(args.remove_account, "remove")
    elif args.toggle_account:
        result = _cmd_update_account(args.toggle_account, "toggle")
    elif args.cycle_color:
        result = _cmd_update_account(args.cycle_color, "color")
    elif args.oauth_login:
        res = run_google_oauth_login()
        result = sync_all_accounts(True)
        if not res.get("ok"):
            result["ok"] = False
            result["errors"] = [res.get("error", "Google OAuth login failed")] + result.get("errors", [])
    elif args.add_event:
        data = _read_secret_json_arg(args.add_event)
        ics.add_local_event(
            LOCAL_ICS_PATH,
            title=data.get("title", ""),
            date_str=data.get("date", dt.date.today().isoformat()),
            start_time=data.get("start", ""),
            end_time=data.get("end", ""),
            location=data.get("location", ""),
        )
        result = sync_all_accounts(True)
    elif args.delete_event:
        ics.delete_local_event(LOCAL_ICS_PATH, args.delete_event.strip())
        result = sync_all_accounts(True)
    else:
        result = sync_all_accounts(bool(args.sync))
    return result


if __name__ == "__main__":
    main()
