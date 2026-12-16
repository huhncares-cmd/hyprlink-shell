"""RFC 5545 iCalendar (.ics) parser, RRULE expander, and local .ics event storage."""

from __future__ import annotations

import datetime as dt
import hashlib
import os
import re
import secrets
from pathlib import Path
from zoneinfo import ZoneInfo

MEET_LINK_RE = re.compile(
    r"https?://(?:meet\.google\.com/[a-z0-9-]+|[a-z0-9.-]*zoom\.us/j/[^\s<>\"']+|teams\.microsoft\.com/l/meetup-join/[^\s<>\"']+)",
    re.IGNORECASE,
)

_SAFE_HTTP_URL_RE = re.compile(r"^https?://[^\s<>\"']+$", re.IGNORECASE)


def sanitize_event_url(raw: str) -> str:
    """Allow only http(s) URLs from untrusted .ics feeds (blocks file://, javascript:, etc.)."""
    val = (raw or "").strip()
    return val if _SAFE_HTTP_URL_RE.match(val) else ""

_WEEKDAY_MAP = {"MO": 0, "TU": 1, "WE": 2, "TH": 3, "FR": 4, "SA": 5, "SU": 6}


def get_local_tz() -> dt.tzinfo:
    try:
        if Path("/etc/localtime").exists():
            real = os.path.realpath("/etc/localtime")
            if "zoneinfo/" in real:
                return ZoneInfo(real.split("zoneinfo/", 1)[1])
    except Exception:
        pass
    return dt.datetime.now().astimezone().tzinfo or dt.timezone.utc


LOCAL_TZ = get_local_tz()


def _unfold_ics(raw_text: str) -> list[str]:
    text = raw_text.replace("\r\n", "\n").replace("\r", "\n")
    lines: list[str] = []
    for line in text.split("\n"):
        if line.startswith((" ", "\t")) and lines:
            lines[-1] += line[1:]
        else:
            lines.append(line)
    return lines


_UNESCAPE_RE = re.compile(r"\\([nN,;\\])")


def _unescape_ics_text(val: str) -> str:
    return _UNESCAPE_RE.sub(lambda m: "\n" if m.group(1) in ("n", "N") else m.group(1), val).strip()


def _parse_ics_prop(line: str) -> tuple[str, dict[str, str], str]:
    if ":" not in line:
        return "", {}, ""
    left, val = line.split(":", 1)
    parts = left.split(";")
    name = parts[0].upper().strip()
    params: dict[str, str] = {}
    for part in parts[1:]:
        if "=" in part:
            k, v = part.split("=", 1)
            params[k.upper().strip()] = v.strip().strip('"')
    return name, params, val


def _parse_ics_datetime(val: str, params: dict[str, str]) -> tuple[dt.datetime, bool]:
    """Returns (timezone-aware datetime in LOCAL_TZ, is_all_day)."""
    v = val.strip()
    if params.get("VALUE") == "DATE" or re.fullmatch(r"\d{8}", v):
        d = dt.datetime.strptime(v[:8], "%Y%m%d").date()
        return dt.datetime(d.year, d.month, d.day, 0, 0, tzinfo=LOCAL_TZ), True

    tz = LOCAL_TZ
    tzid = params.get("TZID", "")
    if tzid:
        try:
            tz = ZoneInfo(tzid)
        except Exception:
            tz = LOCAL_TZ

    if v.endswith("Z"):
        parsed = dt.datetime.strptime(v[:15], "%Y%m%dT%H%M%S").replace(tzinfo=dt.timezone.utc)
        return parsed.astimezone(LOCAL_TZ), False

    clean = v[:15] if len(v) >= 15 else v
    fmt = "%Y%m%dT%H%M%S" if len(clean) == 15 else "%Y%m%dT%H%M"
    return dt.datetime.strptime(clean, fmt).replace(tzinfo=tz).astimezone(LOCAL_TZ), False


def _parse_rrule_parts(rrule_str: str) -> dict[str, str]:
    parts: dict[str, str] = {}
    for token in rrule_str.split(";"):
        if "=" in token:
            k, v = token.split("=", 1)
            parts[k.upper().strip()] = v.strip()
    return parts


def _parse_until(raw: str | None) -> dt.datetime | None:
    if not raw:
        return None
    try:
        until_dt, _ = _parse_ics_datetime(raw, {})
        if until_dt.hour == 0 and until_dt.minute == 0:
            until_dt = until_dt.replace(hour=23, minute=59, second=59)
        return until_dt
    except Exception:
        return None


def _in_window(start: dt.datetime, duration: dt.timedelta, win_start: dt.datetime, win_end: dt.datetime, exdates: set[str]) -> bool:
    return start.strftime("%Y-%m-%d") not in exdates and start + duration >= win_start and start <= win_end


def _expand_weekly_byday(
    start_dt: dt.datetime,
    duration: dt.timedelta,
    interval: int,
    count_limit: int,
    until_dt: dt.datetime | None,
    byday: list[int],
    win_start: dt.datetime,
    win_end: dt.datetime,
    exdates: set[str],
) -> list[tuple[dt.datetime, dt.datetime]]:
    results: list[tuple[dt.datetime, dt.datetime]] = []
    base_monday = start_dt - dt.timedelta(days=start_dt.weekday())
    emitted = 0
    for week_idx in range(400):
        if emitted >= count_limit:
            break
        try:
            week_start = base_monday + dt.timedelta(weeks=week_idx * interval)
        except OverflowError:
            break
        if week_start > win_end:
            break
        for wd in sorted(set(byday)):
            cand = (week_start + dt.timedelta(days=wd)).replace(
                hour=start_dt.hour,
                minute=start_dt.minute,
                second=start_dt.second,
                tzinfo=start_dt.tzinfo,
            )
            if cand < start_dt:
                continue
            if until_dt and cand > until_dt:
                return results
            emitted += 1
            if emitted > count_limit:
                return results
            if _in_window(cand, duration, win_start, win_end, exdates):
                results.append((cand, cand + duration))
    return results


def _advance_occurrence(start_dt: dt.datetime, freq: str, step: int, interval: int) -> dt.datetime | None:
    try:
        if freq == "DAILY":
            return start_dt + dt.timedelta(days=step * interval)
        if freq == "WEEKLY":
            return start_dt + dt.timedelta(weeks=step * interval)
        if freq == "MONTHLY":
            total_m = (start_dt.year * 12 + (start_dt.month - 1)) + step * interval
            ny, nm = divmod(total_m, 12)
            return start_dt.replace(year=ny, month=nm + 1)
        if freq == "YEARLY":
            return start_dt.replace(year=start_dt.year + step * interval)
    except (OverflowError, ValueError):
        return None
    return None


def _expand_rrule(
    rrule_str: str,
    start_dt: dt.datetime,
    end_dt: dt.datetime,
    win_start: dt.datetime,
    win_end: dt.datetime,
    exdates: set[str],
) -> list[tuple[dt.datetime, dt.datetime]]:
    parts = _parse_rrule_parts(rrule_str)
    freq = parts.get("FREQ", "").upper()
    if freq not in ("DAILY", "WEEKLY", "MONTHLY", "YEARLY"):
        return [(start_dt, end_dt)]

    try:
        interval = max(1, min(366, int(parts.get("INTERVAL", "1") or "1")))
    except ValueError:
        interval = 1
    try:
        count_limit = max(1, min(2000, int(parts["COUNT"]))) if parts.get("COUNT", "").isdigit() else 500
    except ValueError:
        count_limit = 500
    until_dt = _parse_until(parts.get("UNTIL"))
    duration = max(dt.timedelta(0), end_dt - start_dt)

    byday = sorted({_WEEKDAY_MAP[d.strip()[-2:]] for d in parts.get("BYDAY", "").split(",") if d.strip()[-2:] in _WEEKDAY_MAP})
    if freq == "WEEKLY" and byday:
        return _expand_weekly_byday(start_dt, duration, interval, count_limit, until_dt, byday, win_start, win_end, exdates)

    results: list[tuple[dt.datetime, dt.datetime]] = []
    emitted = 0
    for step in range(0, 601):
        cur = start_dt if step == 0 else _advance_occurrence(start_dt, freq, step, interval)
        if cur is None:
            # Skip non-existent calendar dates (e.g. Feb 31 / Feb 29 in non-leap years) without duplicating prior dates
            continue
        if cur > win_end or (until_dt and cur > until_dt) or emitted >= count_limit:
            break
        emitted += 1
        if _in_window(cur, duration, win_start, win_end, exdates):
            results.append((cur, cur + duration))
    return results


def split_multiday_occurrence(
    uid: str,
    summary: str,
    description: str,
    location: str,
    url: str,
    occ_start: dt.datetime,
    occ_end: dt.datetime,
    is_all_day: bool,
    account: dict,
) -> list[dict]:
    """Emits an event entry for each covered date so multi-day events show dots on every day."""
    start_date = occ_start.date()
    last_date = (occ_end - dt.timedelta(seconds=1)).date() if (is_all_day or occ_end > occ_start) else start_date
    if last_date < start_date:
        last_date = start_date

    total_days = min(14, (last_date - start_date).days + 1)
    entries: list[dict] = []
    for offset in range(total_days):
        cur_date = start_date + dt.timedelta(days=offset)
        date_str = cur_date.strftime("%Y-%m-%d")
        if is_all_day:
            time_label = "All Day"
            sort_ts = int(dt.datetime(cur_date.year, cur_date.month, cur_date.day, 0, 0, tzinfo=LOCAL_TZ).timestamp())
        else:
            time_label = f"{occ_start.strftime('%H:%M')} – {occ_end.strftime('%H:%M')}"
            sort_ts = int(occ_start.timestamp())

        entries.append(
            {
                "id": f"{uid}_{date_str}",
                "uid": uid,
                "title": summary,
                "date": date_str,
                "start_iso": occ_start.isoformat(),
                "end_iso": occ_end.isoformat(),
                "time_label": time_label,
                "all_day": is_all_day,
                "location": location[:120],
                "url": url,
                "account_id": account.get("id", ""),
                "account_label": account.get("label", "Calendar"),
                "account_type": account.get("type", "ical"),
                "color": account.get("color", "#7aa2f7"),
                "sort_ts": sort_ts,
            }
        )
    return entries


def _build_event_from_props(
    props: list[tuple[str, dict[str, str], str]],
    account: dict,
    win_start: dt.datetime,
    win_end: dt.datetime,
) -> list[dict]:
    fields = {"summary": "(No title)", "description": "", "location": "", "url": "", "uid": "", "status": "CONFIRMED", "rrule": ""}
    dtstart_tuple = None
    dtend_tuple = None
    exdates: set[str] = set()

    for name, params, val in props:
        if name == "SUMMARY":
            fields["summary"] = _unescape_ics_text(val) or "(No title)"
        elif name in ("DESCRIPTION", "LOCATION"):
            fields[name.lower()] = _unescape_ics_text(val)
        elif name in ("URL", "X-GOOGLE-CONFERENCE") and not fields["url"]:
            fields["url"] = val.strip()
        elif name == "UID":
            fields["uid"] = val.strip()
        elif name == "STATUS":
            fields["status"] = val.strip().upper()
        elif name == "RRULE":
            fields["rrule"] = val.strip()
        elif name == "DTSTART":
            try:
                dtstart_tuple = _parse_ics_datetime(val, params)
            except Exception:
                pass
        elif name == "DTEND":
            try:
                dtend_tuple = _parse_ics_datetime(val, params)
            except Exception:
                pass
        elif name == "EXDATE":
            for part in val.split(","):
                try:
                    exdates.add(_parse_ics_datetime(part, params)[0].strftime("%Y-%m-%d"))
                except Exception:
                    pass

    if fields["status"] == "CANCELLED" or not dtstart_tuple:
        return []

    start_dt, is_all_day = dtstart_tuple
    end_dt = dtend_tuple[0] if dtend_tuple else start_dt + (dt.timedelta(days=1) if is_all_day else dt.timedelta(hours=1))
    url = sanitize_event_url(fields["url"])
    if not url:
        match = MEET_LINK_RE.search(f"{fields['location']} {fields['description']}")
        if match:
            url = sanitize_event_url(match.group(0))

    occurrences = _expand_rrule(fields["rrule"], start_dt, end_dt, win_start, win_end, exdates) if fields["rrule"] else [(start_dt, end_dt)]
    out: list[dict] = []
    for occ_start, occ_end in occurrences:
        if occ_end < win_start or occ_start > win_end:
            continue
        uid = fields["uid"] or hashlib.md5(f"{fields['summary']}{occ_start.isoformat()}".encode()).hexdigest()[:12]
        out.extend(
            split_multiday_occurrence(
                uid=uid,
                summary=fields["summary"],
                description=fields["description"],
                location=fields["location"],
                url=url,
                occ_start=occ_start,
                occ_end=occ_end,
                is_all_day=is_all_day,
                account=account,
            )
        )
    return out


def parse_ics_events(raw_ics: str, account: dict, win_start: dt.datetime, win_end: dt.datetime) -> list[dict]:
    in_event = False
    cur_props: list[tuple[str, dict[str, str], str]] = []
    events: list[dict] = []

    for line in _unfold_ics(raw_ics):
        upper = line.strip().upper()
        if upper == "BEGIN:VEVENT":
            in_event = True
            cur_props = []
        elif upper == "END:VEVENT":
            in_event = False
            events.extend(_build_event_from_props(cur_props, account, win_start, win_end))
        elif in_event:
            name, params, val = _parse_ics_prop(line)
            if name:
                cur_props.append((name, params, val))
    return events


def add_local_event(ics_path: Path, title: str, date_str: str, start_time: str = "", end_time: str = "", location: str = "") -> None:
    title = (title or "").strip()
    if not title:
        raise ValueError("Event title cannot be empty")
    day = dt.date.fromisoformat(date_str.strip())
    uid = f"qs-local-{secrets.token_hex(6)}"
    now_utc = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%SZ")

    st, et = start_time.strip(), end_time.strip()
    if st and re.fullmatch(r"\d{1,2}:\d{2}", st):
        sh, sm = (int(x) for x in st.split(":"))
        s_dt = dt.datetime(day.year, day.month, day.day, sh, sm, tzinfo=LOCAL_TZ)
        if et and re.fullmatch(r"\d{1,2}:\d{2}", et):
            eh, em = (int(x) for x in et.split(":"))
            e_dt = dt.datetime(day.year, day.month, day.day, eh, em, tzinfo=LOCAL_TZ)
            if e_dt <= s_dt:
                e_dt = s_dt + dt.timedelta(hours=1)
        else:
            e_dt = s_dt + dt.timedelta(hours=1)
        dtstart = f"DTSTART:{s_dt.astimezone(dt.timezone.utc).strftime('%Y%m%dT%H%M%SZ')}"
        dtend = f"DTEND:{e_dt.astimezone(dt.timezone.utc).strftime('%Y%m%dT%H%M%SZ')}"
    else:
        dtstart = f"DTSTART;VALUE=DATE:{day.strftime('%Y%m%d')}"
        dtend = f"DTEND;VALUE=DATE:{(day + dt.timedelta(days=1)).strftime('%Y%m%d')}"

    clean_title = re.sub(r"[\r\n]+", " ", title).strip()
    clean_location = re.sub(r"[\r\n]+", " ", location or "").strip()
    vevent = "\n".join(
        [
            "BEGIN:VEVENT",
            f"UID:{uid}",
            f"DTSTAMP:{now_utc}",
            dtstart,
            dtend,
            f"SUMMARY:{clean_title}",
            f"LOCATION:{clean_location}" if clean_location else "TRANSP:OPAQUE",
            "END:VEVENT",
        ]
    )

    ics_path.parent.mkdir(parents=True, exist_ok=True)
    content = ics_path.read_text(encoding="utf-8", errors="replace") if ics_path.exists() else ""
    if "END:VCALENDAR" in content:
        head, tail = content.rsplit("END:VCALENDAR", 1)
        content = head + vevent + "\nEND:VCALENDAR" + tail
    else:
        content = f"BEGIN:VCALENDAR\nVERSION:2.0\nPRODID:-//Quickshell//Calendar//EN\n{vevent}\nEND:VCALENDAR\n"
    import qs_common as qc

    qc.write_text(ics_path, content, mode=0o600)


def delete_local_event(ics_path: Path, uid: str) -> None:
    if not ics_path.exists() or not uid:
        return
    raw = ics_path.read_text(encoding="utf-8", errors="replace")
    pattern = re.compile(
        r"BEGIN:VEVENT\r?\n(?:(?!END:VEVENT).)*?UID:" + re.escape(uid) + r"\r?\n(?:(?!END:VEVENT).)*?END:VEVENT\r?\n?",
        re.DOTALL,
    )
    import qs_common as qc

    qc.write_text(ics_path, pattern.sub("", raw), mode=0o600)
