"""
Export static JSON for the React app from data/f1.duckdb.

Two kinds of file, both under public/data/:

1. sessions/<session_key>.json - one per session that has raw per-session data
   (2025-2026 Race and Qualifying so far):
       {
         "session": {...},  "meeting": {...},        # single objects
         "drivers": [...], "laps": [...], "stints": [...],
         "session_result": [...], "weather": [...],
         "race_control": [...], "team_radio": [...],
         "position": [...]       # only when session_result is empty
       }
   Each list holds the session's rows in the order the API sent them.

2. index.json - the full schedule (every meeting, with its sessions nested
   and sorted by date).

Incremental by default. A session is exported when:
  - new:             it has raw data but no file in public/data/sessions/
  - raw data newer:  one of its per-session raw Parquet files (drivers, laps,
                     ...) is newer than its exported file. Schedule files
                     aren't counted: the current season's is re-downloaded on
                     every ingest, so it would flag every session every run.
                     A schedule-only change reaches index.json straight away
                     and reaches the session files on --all.
  - forced:          --force --session-keys K1,K2
  - all:             --all
Otherwise it's skipped as up to date.

Files are only rewritten when their content changes, so unchanged files
don't create new git versions. A re-export with identical content just
updates the file's timestamp, so it isn't treated as stale on the next run.

index.json is always rebuilt by merging: it starts from the existing
index.json, adds or updates every meeting and session in the database (the
database wins), and keeps everything else. A database holding only part of
the schedule (e.g. a scheduled job's) never removes meetings. Every
"exported" flag comes from whether the session file exists.
generated_at is the time the index content last changed: if nothing but
generated_at would differ, the file is left as it is.

Which fields are exported:
- Only the fields in EXPORT_FIELDS (session files) and INDEX_FIELDS
  (index.json): an allow-list of what the app reads, plus a few kept on
  purpose. A field OpenF1 adds later stays out until it's added here.
  docs/export_fields.md lists what's kept, what's dropped and why; the full
  data stays in data/f1.duckdb.

Reads the cleaned models built by pipeline/build.py (run it first): see
"Reading (from the cleaned models)" below for which table feeds which object.

Matching the API exactly (for the fields that are exported):
- Fields are written in the API's own order (the EXPORT_FIELDS lists), except
  weather, which keeps each session's source-file order (read from the Parquet
  schema: metadata only). points is written for races only, as OpenF1 does.
- Rows keep the API's order (source_row), timestamps and gmt_offset go back to
  OpenF1's text form, rainfall to 0/1, and session_result.position, duration
  and gap_to_leader are decoded from their original JSON text: 1, "RT",
  [90.1, 89.7, null], the integer 0 for the winner's gap.
- Stints use OpenF1's lap_end and compound; the models' inferred lap and
  'UNKNOWN' -> NULL are analysis fixes that don't go to the app.

Every file is written compactly to a temp file and renamed into place.
Contacts no API: it only reads the database and the raw files' metadata.

Run from anywhere:
    python pipeline/export.py                             # new + stale sessions
    python pipeline/export.py --dry-run                   # show the plan only
    python pipeline/export.py --session-keys 11369,11384  # only these, if needed
    python pipeline/export.py --force --session-keys 11369   # re-export these
    python pipeline/export.py --all                       # re-export everything
    python pipeline/export.py --year 2026                 # only 2026 sessions
    python pipeline/export.py --db X.duckdb --out-dir DIR # other database/output
"""

import argparse
import json
import os
import sys
from collections import Counter
from datetime import datetime, timedelta, timezone
from functools import lru_cache
from pathlib import Path

import duckdb
import pyarrow.parquet as pq

import ingest  # same folder: reuse the repo paths, schemas and JSON decoding

# --- Settings -----------------------------------------------------------------

DB_PATH = ingest.REPO_ROOT / "data" / "f1.duckdb"
OUT_DIR = ingest.REPO_ROOT / "public" / "data"
SESSIONS_DIR = OUT_DIR / "sessions"
INDEX_PATH = OUT_DIR / "index.json"

# Per-session endpoints written to every session file, in this order.
SESSION_FILE_ENDPOINTS = [
    "drivers", "laps", "stints", "session_result",
    "weather", "race_control", "team_radio",
]
# Written only when session_result is empty (the app then builds fallback
# results from positions, like loadSessionData in src/api.js).
FALLBACK_ENDPOINT = "position"
SOURCE_ENDPOINTS = SESSION_FILE_ENDPOINTS + [FALLBACK_ENDPOINT]

# Why a session is exported, in the order the summary lists them.
REASONS = ["new", "raw data newer", "forced", "all"]

# Allow-lists: the only fields written, per object, IN THE ORDER THEY'RE
# WRITTEN: the API's own field order, so a re-export is byte-identical to the
# OpenF1-shaped files the app already reads. Weather is the exception: OpenF1
# sends its fields in a different order in each session, so weather keeps the
# order of its source file (WEATHER_FIELD_ORDER_FROM_SOURCE). Why each field is
# kept or dropped: docs/export_fields.md.
_SESSION_FIELDS = [   # whole object kept, so it matches /sessions exactly
    "session_key", "session_type", "session_name", "date_start", "date_end",
    "meeting_key", "circuit_key", "circuit_short_name", "country_key",
    "country_code", "country_name", "location", "gmt_offset", "year", "is_cancelled",
]
_MEETING_FIELDS = [   # whole object kept, so it matches /meetings exactly
    "meeting_key", "meeting_name", "meeting_official_name", "location",
    "country_key", "country_code", "country_name", "country_flag", "circuit_key",
    "circuit_short_name", "circuit_type", "circuit_info_url", "circuit_image",
    "gmt_offset", "date_start", "date_end", "year", "is_cancelled",
]
EXPORT_FIELDS = {
    "session": _SESSION_FIELDS,
    "meeting": _MEETING_FIELDS,
    "drivers": ["driver_number", "name_acronym", "team_name", "team_colour",
                "first_name", "last_name", "headshot_url"],
    "laps": ["driver_number", "lap_number", "date_start",   # date_start: Ghost Car
             "duration_sector_1", "duration_sector_2", "duration_sector_3",
             "is_pit_out_lap", "lap_duration"],
    "stints": ["driver_number", "lap_start", "lap_end", "compound"],
    # points: races only (OpenF1 doesn't send it for qualifying)
    "session_result": ["position", "driver_number", "number_of_laps", "points",
                       "dnf", "dns", "dsq", "duration", "gap_to_leader"],
    "weather": ["date", "air_temperature", "track_temperature", "humidity",
                "rainfall", "wind_direction", "wind_speed"],
    "race_control": ["date", "category", "flag", "message"],
    "team_radio": ["driver_number", "date", "recording_url"],
    "position": ["date", "position", "driver_number"],
}
INDEX_FIELDS = {
    "meeting": ["meeting_key", "meeting_official_name", "location", "date_start",
                "year", "is_cancelled"],
    "session": ["session_key", "session_type", "session_name", "date_start",
                "date_end", "meeting_key", "location", "year", "is_cancelled"],
}




# --- Command-line options -----------------------------------------------------

def parse_args():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[1])
    parser.add_argument("--session-keys", type=ingest.parse_int_list, default=None,
                        help="comma-separated session keys: only consider these sessions")
    parser.add_argument("--year", type=ingest.parse_int_list, default=None,
                        help="comma-separated years, e.g. 2025,2026: only consider "
                             "sessions from these years (index.json is still rebuilt "
                             "in full)")
    parser.add_argument("--force", action="store_true",
                        help="re-export the --session-keys sessions even if up to date")
    parser.add_argument("--all", action="store_true",
                        help="re-export every session with raw data")
    parser.add_argument("--dry-run", action="store_true",
                        help="list what would be exported and why; write nothing")
    parser.add_argument("--db", type=Path, default=DB_PATH,
                        help="database to read (default: data/f1.duckdb)")
    parser.add_argument("--out-dir", type=Path, default=OUT_DIR,
                        help="output folder (default: public/data)")
    args = parser.parse_args()
    if args.force and args.session_keys is None:
        parser.error("--force needs --session-keys")
    if args.all and args.session_keys is not None:
        parser.error("--all can't be combined with --session-keys")
    return args


# --- Reading (from the cleaned models) -----------------------------------------
#
# Each object comes from the cleaned model for its grain (sql/models/, built by
# pipeline/build.py): session -> dim_session, meeting -> dim_meeting, laps ->
# fct_laps, stints -> stints_clean, session_result -> fct_results, weather ->
# fct_weather, position -> fct_positions. drivers, race_control and team_radio
# have no cleaning rules and no session-level model, so they come from
# stg_drivers, stg_race_control and stg_team_radio. So rows the cleaning
# removed (phantom stints, P23 positions, the #236 pit row) never reach the app.
#
# Values are written exactly as OpenF1 sends them:
#   - rows in the API's order (source_row: the row's position in its source file)
#   - timestamps back to ISO text: '2025-03-15T05:40:49.322000+00:00', with a
#     fraction only when there are microseconds (as in every raw string)
#   - gmt_offset back to text ('03:00:00', '-05:00:00'); rainfall back to 0/1
#   - session_result values decoded from their original JSON text (*_raw), so
#     the winner's gap stays the integer 0 and lists stay lists
#   - stints use OpenF1's lap_end and compound (lap_end_raw, compound_raw): the
#     inferred DNF lap and 'UNKNOWN' -> NULL are analysis fixes, not app changes

# The model or table each object is read from, its key column, and the SELECT
# list (aliases are the API field names). Rows are ordered by source_row.
SOURCES = {
    "drivers": ("stg_drivers", """driver_number, name_acronym, team_name, team_colour,
                first_name, last_name, headshot_url"""),
    "laps": ("fct_laps", """driver_number, lap_number, date_start, duration_sector_1,
             duration_sector_2, duration_sector_3, is_pit_out_lap, lap_duration"""),
    "stints": ("stints_clean", """driver_number, lap_start, lap_end_raw AS lap_end,
               compound_raw AS compound"""),
    "session_result": ("fct_results", """position_raw AS position, driver_number, number_of_laps,
                       points, dnf, dns, dsq, duration_raw AS duration,
                       gap_to_leader_raw AS gap_to_leader, session_name"""),
    "weather": ("fct_weather", """date, air_temperature, track_temperature, humidity,
                CAST(rainfall AS INTEGER) AS rainfall, wind_direction, wind_speed, source_file"""),
    "race_control": ("stg_race_control", "date, category, flag, message"),
    "team_radio": ("stg_team_radio", "driver_number, date, recording_url"),
    "position": ("fct_positions", "date, position, driver_number"),
}
# Extra WHERE conditions per object
SOURCE_FILTERS = {"session_result": "has_result_row"}
JSON_TEXT_FIELDS = {"position", "duration", "gap_to_leader"}   # session_result


@lru_cache(maxsize=None)
def file_columns(source_file):
    """The columns stored in one source Parquet file (read from its metadata):
    the API's field order for that session (used for weather)."""
    return pq.ParquetFile(ingest.REPO_ROOT / source_file).schema_arrow.names


def gmt_offset_text(delta):
    """An INTERVAL (timedelta) as OpenF1's text: '03:00:00', '-05:00:00'."""
    seconds = int(delta.total_seconds())
    sign = "-" if seconds < 0 else ""
    seconds = abs(seconds)
    return f"{sign}{seconds // 3600:02d}:{seconds % 3600 // 60:02d}:{seconds % 60:02d}"


def api_value(value):
    """A database value in OpenF1's JSON form (timestamps and intervals as text)."""
    if isinstance(value, datetime):
        return value.isoformat()          # UTC session: '...T05:40:49.322000+00:00'
    if isinstance(value, timedelta):
        return gmt_offset_text(value)
    return value


def keep_fields(row, allowed):
    """A row with only the allowed fields, in the row's own order."""
    return {k: v for k, v in row.items() if k in allowed}


def keep_fields_all(rows, allowed):
    return [keep_fields(row, allowed) for row in rows]


def table_names(con):
    """Names of the tables in the database (a partial database may lack some)."""
    return {name for (name,) in con.execute("SELECT table_name FROM information_schema.tables").fetchall()}


def fetch_dicts(con, sql, params=()):
    """Rows of a query as dicts with API-form values."""
    cursor = con.execute(sql, params)
    names = [col[0] for col in cursor.description]
    return [{n: api_value(v) for n, v in zip(names, values)} for values in cursor.fetchall()]


def object_rows(con, name, session_key):
    """One object's rows for a session, as OpenF1 sent them ([] if its table
    doesn't exist)."""
    table, columns = SOURCES[name]
    if table not in table_names(con):
        return []
    where = "session_key = ?" + (f" AND {SOURCE_FILTERS[name]}" if name in SOURCE_FILTERS else "")
    rows = fetch_dicts(con, f"SELECT {columns} FROM {table} WHERE {where} ORDER BY source_row",
                       [session_key])
    out = []
    for row in rows:
        if name == "session_result":
            for field in JSON_TEXT_FIELDS:
                row[field] = ingest.decode_json_text(row[field])
            if row.pop("session_name") != "Race":
                row.pop("points")                  # OpenF1 sends points for races only
        if name == "weather":
            # this session's own field order, as OpenF1 sent it
            order = file_columns(row.pop("source_file"))
            row = {f: row[f] for f in order if f in row}
        else:
            row = {f: row[f] for f in EXPORT_FIELDS[name] if f in row}
        out.append(row)
    return out


def schedule_row(con, table, key_column, key, fields):
    """One dim_session / dim_meeting row with the given API fields, or None."""
    rows = fetch_dicts(con, f"SELECT {', '.join(fields)} FROM {table} WHERE {key_column} = ?", [key])
    return rows[0] if rows else None


def source_files_by_session(con):
    """{session_key: {raw file, ...}} for every session with per-session data
    (from the staging tables' source_file: which raw files feed each session)."""
    tables = table_names(con)
    parts = [f"SELECT DISTINCT session_key, source_file FROM stg_{e}"
             for e in SOURCE_ENDPOINTS if f"stg_{e}" in tables]
    result = {}
    if parts:
        for key, source in con.execute(" UNION ".join(parts)).fetchall():
            result.setdefault(key, set()).add(source)
    return result


def exportable_session_keys(con):
    """Every session_key with rows in any object a session file holds."""
    tables = table_names(con)
    parts = [f"SELECT session_key FROM {SOURCES[e][0]}"
             + (f" WHERE {SOURCE_FILTERS[e]}" if e in SOURCE_FILTERS else "")
             for e in SESSION_FILE_ENDPOINTS if SOURCES[e][0] in tables]
    if not parts:
        return []
    union = " UNION ".join(parts)
    return [k for (k,) in con.execute(f"SELECT DISTINCT session_key FROM ({union}) ORDER BY 1").fetchall()]


def session_years(con):
    """{session_key: year} from dim_session ({} if it isn't built)."""
    if "dim_session" not in table_names(con):
        return {}
    return dict(con.execute("SELECT session_key, year FROM dim_session").fetchall())


def newest_mtime(source_files):
    """Latest modification time (ns) among a session's raw files (missing ones ignored)."""
    times = [(ingest.REPO_ROOT / f).stat().st_mtime_ns
             for f in source_files if (ingest.REPO_ROOT / f).exists()]
    return max(times, default=0)


# --- Planning -----------------------------------------------------------------

def plan_exports(con, args, sessions_dir):
    """Decide which sessions to export. Returns (plan, skipped):
    plan is [(session_key, reason), ...]; skipped counts up-to-date sessions."""
    available = exportable_session_keys(con)
    keys = available
    if args.session_keys is not None:
        missing = sorted(set(args.session_keys) - set(available))
        if missing:
            sys.exit(f"No raw data for session key(s) {missing}; nothing written.")
        keys = args.session_keys
    if args.year is not None:
        # Uses each session's year from the schedule; no years are built in.
        years = session_years(con)
        keys = [k for k in keys if years.get(k) in args.year]
        print(f"Year filter {','.join(map(str, args.year))}: {len(keys)} session(s) with raw data")

    sources = source_files_by_session(con)
    plan, skipped = [], 0
    for key in keys:
        path = sessions_dir / f"{key}.json"
        if args.all:
            reason = "all"
        elif args.force:
            reason = "forced"
        elif not path.exists():
            reason = "new"
        elif newest_mtime(sources.get(key, ())) > path.stat().st_mtime_ns:
            reason = "raw data newer"
        else:
            skipped += 1
            continue
        plan.append((key, reason))
    return plan, skipped


# --- Session files ------------------------------------------------------------

def build_session(con, session_key):
    """Everything one session file holds, keyed by object name, or None if
    the database has no schedule row for the session or its meeting."""
    session = schedule_row(con, "dim_session", "session_key", session_key, EXPORT_FIELDS["session"])
    if session is None:
        return None
    meeting = schedule_row(con, "dim_meeting", "meeting_key", session["meeting_key"],
                           EXPORT_FIELDS["meeting"])
    if meeting is None:
        return None
    data = {"session": session, "meeting": meeting}
    for name in SESSION_FILE_ENDPOINTS:
        data[name] = object_rows(con, name, session_key)
    if not data["session_result"]:
        data[FALLBACK_ENDPOINT] = object_rows(con, FALLBACK_ENDPOINT, session_key)
    return data


def export_sessions(con, plan, sessions_dir):
    """Export each planned session. Returns {"written": [...], "unchanged": [...],
    "no_schedule": [...]} of session keys."""
    outcome = {"written": [], "unchanged": [], "no_schedule": []}
    for key, _reason in plan:
        data = build_session(con, key)
        if data is None:
            print(f"  WARNING: session {key} has raw data but no schedule row; not exported")
            outcome["no_schedule"].append(key)
            continue
        changed = write_if_changed(sessions_dir / f"{key}.json", data)
        outcome["written" if changed else "unchanged"].append(key)
    return outcome


# --- Index --------------------------------------------------------------------

def by_date(row, key_field):
    """Sort key: date_start as a real timestamp, then the key for ties."""
    start = row.get("date_start")
    when = datetime.fromisoformat(start) if start else datetime.max.replace(tzinfo=timezone.utc)
    return (when, row[key_field])


def load_index(index_path):
    """The existing index.json, or None if there isn't one."""
    if not index_path.exists():
        return None
    with open(index_path, encoding="utf-8") as f:
        return json.load(f)


def merge_index(existing, con, sessions_dir, will_exist=()):
    """The new index: the existing one plus every meeting and session in the
    database (the database wins), with every exported flag set from the
    session files. will_exist: session keys to count as exported (dry run)."""
    meetings, sessions = {}, {}
    # 1. Start from the existing index (re-applying the allow-list).
    for m in (existing or {}).get("meetings", []):
        meetings[m["meeting_key"]] = keep_fields(m, INDEX_FIELDS["meeting"])
        for s in m.get("sessions", []):
            sessions[s["session_key"]] = keep_fields(s, INDEX_FIELDS["session"])
    # 2. Add or replace with what the database has.
    for m in fetch_dicts(con, f"SELECT {', '.join(INDEX_FIELDS['meeting'])} FROM dim_meeting"):
        meetings[m["meeting_key"]] = m
    for s in fetch_dicts(con, f"SELECT {', '.join(INDEX_FIELDS['session'])} FROM dim_session"):
        sessions[s["session_key"]] = s

    # 3. Nest sessions under meetings, both sorted by date.
    nested = {key: {**m, "sessions": []} for key, m in meetings.items()}
    for s in sorted(sessions.values(), key=lambda s: by_date(s, "session_key")):
        if s["meeting_key"] not in nested:
            print(f"  WARNING: session {s['session_key']} has no meeting "
                  f"{s['meeting_key']}; left out of the index")
            continue
        key = s["session_key"]
        exported = key in will_exist or (sessions_dir / f"{key}.json").exists()
        nested[s["meeting_key"]]["sessions"].append({**s, "exported": exported})

    all_sessions = [s for m in nested.values() for s in m["sessions"]]
    exported_ends = [s["date_end"] for s in all_sessions if s["exported"] and s["date_end"]]
    return {
        "generated_at": None,     # set when the file is written
        # date_end values are ISO strings in UTC, so max() on text is chronological.
        "last_exported_date_end": max(exported_ends, default=None),
        "meetings": sorted(nested.values(), key=lambda m: by_date(m, "meeting_key")),
    }


def same_index(a, b):
    """True if two indexes differ at most in generated_at."""
    if a is None or b is None:
        return False
    strip = lambda index: {k: v for k, v in index.items() if k != "generated_at"}
    return strip(a) == strip(b)


def export_index(con, existing, index_path, sessions_dir):
    """Merge and write index.json if its content changed. Returns (index, written)."""
    index = merge_index(existing, con, sessions_dir)
    if same_index(index, existing):
        return existing, False
    index["generated_at"] = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    write_json_atomic(index_path, index)
    return index, True


# --- Writing ------------------------------------------------------------------

def to_json_bytes(data):
    """Compact JSON, exactly as written to disk."""
    return json.dumps(data, ensure_ascii=False, separators=(",", ":")).encode("utf-8")


def write_json_atomic(path, data):
    """Write compact JSON to path.tmp, then rename it over path."""
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_bytes(to_json_bytes(data))
    os.replace(tmp, path)   # atomic on the same filesystem


def write_if_changed(path, data):
    """Write the file only if its content would change. Returns True if written.

    If the content is identical, the file is left alone apart from its
    timestamp, which is updated so it no longer looks older than its raw data."""
    if path.exists() and path.read_bytes() == to_json_bytes(data):
        os.utime(path)
        return False
    write_json_atomic(path, data)
    return True


# --- Reporting ----------------------------------------------------------------

def mb(n_bytes):
    return f"{n_bytes / 1024 / 1024:.2f} MB"


def print_plan(plan, skipped):
    reasons = Counter(reason for _, reason in plan)
    print(f"Sessions to export: {len(plan)}  "
          f"({', '.join(f'{r}: {reasons[r]}' for r in REASONS)})")
    print(f"Skipped, up to date: {skipped}")


def print_index_summary(index, written, index_path, label="index.json"):
    sessions = [s for m in index["meetings"] for s in m["sessions"]]
    print(f"{label}: {'written' if written else 'unchanged, not rewritten'}")
    print(f"  meetings: {len(index['meetings'])}, sessions: {len(sessions)}, "
          f"exported: {sum(s['exported'] for s in sessions)}")
    print(f"  last_exported_date_end: {index['last_exported_date_end']}")
    if index_path.exists():
        print(f"  size: {index_path.stat().st_size / 1024:.1f} KB")


# --- Main ---------------------------------------------------------------------

def main():
    args = parse_args()
    sessions_dir = args.out_dir / "sessions"
    index_path = args.out_dir / "index.json"
    print(f"Database: {args.db}\nOutput:   {args.out_dir}\n")

    con = duckdb.connect(str(args.db), read_only=True)
    con.execute("SET TimeZone = 'UTC'")   # timestamps come back as UTC (+00:00)
    try:
        plan, skipped = plan_exports(con, args, sessions_dir)
        existing = load_index(index_path)

        if args.dry_run:
            print_plan(plan, skipped)
            for key, reason in plan:
                print(f"  would export {key}: {reason}")
            preview = merge_index(existing, con, sessions_dir, will_exist={k for k, _ in plan})
            print(f"\nDry run: nothing written. index.json would "
                  f"{'stay the same' if same_index(preview, existing) else 'change'}.")
            print_index_summary(preview, False, index_path, label="index.json (preview)")
            return

        # Session files first, so the index's exported flags see them.
        outcome = export_sessions(con, plan, sessions_dir)
        index, index_written = export_index(con, existing, index_path, sessions_dir)
    finally:
        con.close()

    print_plan(plan, skipped)
    for key, reason in plan:
        state = ("written" if key in outcome["written"] else
                 "unchanged, not rewritten" if key in outcome["unchanged"] else "no schedule row")
        print(f"  {key}: {reason} -> {state}")
    print(f"Written (content changed): {len(outcome['written'])}")
    print(f"Unchanged, not rewritten:  {len(outcome['unchanged'])}")
    if outcome["no_schedule"]:
        print(f"Not exported, no schedule row: {len(outcome['no_schedule'])}")
    files = list(sessions_dir.glob("*.json"))
    print(f"Session files on disk: {len(files)}, {mb(sum(f.stat().st_size for f in files))}\n")
    print_index_summary(index, index_written, index_path)


if __name__ == "__main__":
    main()
