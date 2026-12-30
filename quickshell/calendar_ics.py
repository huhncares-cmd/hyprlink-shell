"""RFC 5545 iCalendar (.ics) parser, RRULE expander, and local .ics event storage."""

from __future__ import annotations

import calendar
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


def _parse_ics_datetime(val: str, params: dict[str, str], *, local: bool = True) -> tuple[dt.datetime, bool]:
    """Returns (timezone-aware datetime in LOCAL_TZ or in its own time zone, is_all_day)."""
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
        return (parsed.astimezone(LOCAL_TZ) if local else parsed), False

    clean = v[:15] if len(v) >= 15 else v
    fmt = "%Y%m%dT%H%M%S" if len(clean) == 15 else "%Y%m%dT%H%M"
    parsed = dt.datetime.strptime(clean, fmt).replace(tzinfo=tz)
    return (parsed.astimezone(LOCAL_TZ) if local else parsed), False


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


_BYDAY_RE = re.compile(r"([+-]?\d{1,2})?(MO|TU|WE|TH|FR|SA|SU)")
_MAX_PERIODS = 40_000  # a daily event since 1920


def _numbers(raw: str, limit: int) -> list[int]:
    """The list of a rule part like BYMONTHDAY=1,-1."""
    found = [int(n) for n in raw.split(",") if re.fullmatch(r"[+-]?\d{1,3}", n.strip())]
    return [n for n in found if 0 < abs(n) <= limit]


def _month_days(year: int, month: int) -> list[dt.date]:
    return [dt.date(year, month, d) for d in range(1, calendar.monthrange(year, month)[1] + 1)]


def _pick_weekdays(days: list[dt.date], byday: list[tuple[int, int]]) -> list[dt.date]:
    """`days` (a month or a year) reduced to rules like 2MO (second Monday), -1FR (last Friday) or TU (every)."""
    picked: set[dt.date] = set()
    for nth, weekday in byday:
        matching = [d for d in days if d.weekday() == weekday]
        if nth == 0:
            picked.update(matching)
        elif abs(nth) <= len(matching):
            picked.add(matching[nth - 1 if nth > 0 else nth])
    return sorted(picked)


class _Rule:
    """The parts of an RRULE that calendars use (RFC 5545, without BYWEEKNO, BYYEARDAY and times of day)."""

    def __init__(self, text: str, start: dt.date) -> None:
        parts = _parse_rrule_parts(text)
        self.start = start
        self.freq = parts.get("FREQ", "").upper()
        self.interval = max(1, int(parts["INTERVAL"])) if parts.get("INTERVAL", "").isdigit() else 1
        self.count = int(parts["COUNT"]) if parts.get("COUNT", "").isdigit() else 0
        self.until = _parse_until(parts.get("UNTIL"))
        self.byday = [(int(n or 0), _WEEKDAY_MAP[day]) for n, day in _BYDAY_RE.findall(parts.get("BYDAY", "").upper())]
        self.monthdays = _numbers(parts.get("BYMONTHDAY", ""), 31)
        self.months = sorted({m for m in _numbers(parts.get("BYMONTH", ""), 12) if m > 0})
        self.setpos = _numbers(parts.get("BYSETPOS", ""), 366)
        self.week_start = _WEEKDAY_MAP.get(parts.get("WKST", "MO").upper(), 0)

    def _in_month(self, year: int, month: int) -> list[dt.date]:
        days = _month_days(year, month)
        if self.monthdays:
            wanted = {n if n > 0 else len(days) + 1 + n for n in self.monthdays}
            weekdays = {weekday for _nth, weekday in self.byday}
            return [d for d in days if d.day in wanted and (not weekdays or d.weekday() in weekdays)]
        if self.byday:
            return _pick_weekdays(days, self.byday)
        return [d for d in days if d.day == self.start.day]  # no 31st in this month: no event

    def _period(self, index: int) -> list[dt.date]:
        """All matching days of the period (day, week, month, year) number `index` after the start."""
        step = index * self.interval
        if self.freq == "DAILY":
            day = self.start + dt.timedelta(days=step)
            last = calendar.monthrange(day.year, day.month)[1]
            fits = (not self.byday or day.weekday() in {w for _n, w in self.byday}) and \
                (not self.monthdays or day.day in self.monthdays or day.day - last - 1 in self.monthdays)
            days = [day] if fits else []
        elif self.freq == "WEEKLY":
            first = self.start - dt.timedelta(days=(self.start.weekday() - self.week_start) % 7) + dt.timedelta(weeks=step)
            weekdays = {w for _n, w in self.byday} or {self.start.weekday()}
            days = [d for d in (first + dt.timedelta(days=n) for n in range(7)) if d.weekday() in weekdays]
        elif self.freq == "MONTHLY":
            year, month = divmod(self.start.year * 12 + self.start.month - 1 + step, 12)
            days = self._in_month(year, month + 1)
        else:
            year = self.start.year + step
            if self.byday and not self.months and not self.monthdays:
                days = _pick_weekdays([d for m in range(1, 13) for d in _month_days(year, m)], self.byday)
            else:
                months = self.months or (range(1, 13) if self.monthdays else [self.start.month])
                days = [d for m in months for d in self._in_month(year, m)]
        if self.months and self.freq != "YEARLY":
            days = [d for d in days if d.month in self.months]
        if self.setpos:
            days = sorted({days[n - 1 if n > 0 else n] for n in self.setpos if abs(n) <= len(days)})
        return days

    def dates(self, not_before: dt.date, not_after: dt.date):
        """Matching days in order. Days before `not_before` are skipped unless they have to be counted."""
        first = 0
        if not self.count and not_before > self.start:
            length = {"DAILY": 1, "WEEKLY": 7, "MONTHLY": 31, "YEARLY": 366}[self.freq] * self.interval
            first = max(0, (not_before - self.start).days // length - 1)
        given = 0
        for index in range(first, first + _MAX_PERIODS):
            try:
                days = self._period(index)
            except (OverflowError, ValueError):  # past the year 9999
                return
            for day in days:
                if day < self.start:
                    continue
                if day > not_after or (self.count and given >= self.count):
                    return
                given += 1
                yield day
            if not days and self._begins_after(index, not_after):
                return

    def _begins_after(self, index: int, day: dt.date) -> bool:
        """Ends the search in rules that never match, like February 30th."""
        shortest = {"DAILY": 1, "WEEKLY": 7, "MONTHLY": 28, "YEARLY": 365}[self.freq] * self.interval
        return self.start + dt.timedelta(days=(index - 1) * shortest) > day


def _expand_rrule(
    rrule_str: str,
    start_dt: dt.datetime,
    end_dt: dt.datetime,
    win_start: dt.datetime,
    win_end: dt.datetime,
    exdates: set[str],
) -> list[tuple[dt.datetime, dt.datetime]]:
    """Occurrences inside the window. `start_dt` is in the time zone of the event: "every Monday" at
    20:00 in New York is a Tuesday here."""
    rule = _Rule(rrule_str, start_dt.date())
    if rule.freq not in ("DAILY", "WEEKLY", "MONTHLY", "YEARLY"):
        return [(start_dt, end_dt)]
    duration = max(dt.timedelta(0), end_dt - start_dt)
    margin = dt.timedelta(days=1)  # the window is in local time
    results: list[tuple[dt.datetime, dt.datetime]] = []
    for day in rule.dates((win_start - duration - margin).date(), (win_end + margin).date()):
        begin = dt.datetime.combine(day, start_dt.time(), tzinfo=start_dt.tzinfo)
        if rule.until and begin > rule.until:
            break
        local, local_end = begin.astimezone(LOCAL_TZ), (begin + duration).astimezone(LOCAL_TZ)
        if local.strftime("%Y-%m-%d") not in exdates and local_end >= win_start and local <= win_end:
            results.append((local, local_end))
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
    moved: dict[str, set[str]] | None = None,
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
                dtstart_tuple = _parse_ics_datetime(val, params, local=False)
            except Exception:
                pass
        elif name == "DTEND":
            try:
                dtend_tuple = _parse_ics_datetime(val, params, local=False)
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

    if fields["rrule"]:
        exdates |= (moved or {}).get(fields["uid"], set())
        occurrences = _expand_rrule(fields["rrule"], start_dt, end_dt, win_start, win_end, exdates)
    else:
        occurrences = [(start_dt.astimezone(LOCAL_TZ), end_dt.astimezone(LOCAL_TZ))]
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


def _moved_occurrences(events: list[list[tuple[str, dict[str, str], str]]]) -> dict[str, set[str]]:
    """uid -> days whose occurrence was changed or cancelled: that one is an event of its own."""
    moved: dict[str, set[str]] = {}
    for props in events:
        uid = next((val.strip() for name, _params, val in props if name == "UID"), "")
        for name, params, val in props:
            if name == "RECURRENCE-ID" and uid:
                try:
                    moved.setdefault(uid, set()).add(_parse_ics_datetime(val, params)[0].strftime("%Y-%m-%d"))
                except ValueError:
                    pass
    return moved


def parse_ics_events(raw_ics: str, account: dict, win_start: dt.datetime, win_end: dt.datetime) -> list[dict]:
    found: list[list[tuple[str, dict[str, str], str]]] = []
    # Alarms and other blocks inside an event have descriptions and times of their own.
    blocks: list[str] = []
    for line in _unfold_ics(raw_ics):
        name, params, val = _parse_ics_prop(line)
        if name == "BEGIN":
            blocks.append(val.strip().upper())
            if blocks[-1] == "VEVENT":
                found.append([])
        elif name == "END":
            if blocks:
                blocks.pop()
        elif name and blocks and blocks[-1] == "VEVENT":
            found[-1].append((name, params, val))
    moved = _moved_occurrences(found)
    return [event for props in found for event in _build_event_from_props(props, account, win_start, win_end, moved)]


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
