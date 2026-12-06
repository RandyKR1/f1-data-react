"""
Build the modelled tables in data/f1.duckdb by running SQL files.

1. Runs load.py first (unless --no-load), because load.py rebuilds
   data/f1.duckdb from the raw files from scratch, which removes any tables
   built here. So staging is always rebuilt on top of a fresh load.
2. Runs every .sql file in sql/staging/, then sql/models/, then sql/marts/,
   each folder in filename order (01_..., 02_...), against data/f1.duckdb.
   Staging cleans the raw tables one to one; models build on staging; marts
   are analysis tables built on the models (before the checks, so the checks
   cover them too). For each file it prints the file name, how long it took, and the
   row count of the table it created (the last
   "CREATE OR REPLACE TABLE <name>" in the file). It stops at the first error.

3. Runs the quality checks in sql/checks/ (filename order). Each check is a
   SELECT that returns the rows violating a rule, so zero rows means it
   passes. Each file starts with two header lines:
       -- severity: FAIL      (FAIL stops the build, WARN only reports)
       -- description: one line saying what the check guarantees
   Known, explained exceptions are listed in docs/reference/check_exceptions.csv
   (check, session_key, driver_number, reason). A violating row that matches
   one is reported as "excepted" with its reason instead of failing; the check
   itself stays strict. An exception that no longer matches any row is
   reported as a WARN (stale), so the list can't hide anything silently.
   Prints a summary table, writes docs/quality_report.md (or --report-path /
   $QUALITY_REPORT_PATH), and exits with
   status 1 if any FAIL check returns rows (or errors, or lacks a header).

   Scope. By default the checks judge only the sessions present in the
   database (those with a drivers file), so a partial database works: e.g.
   the scheduled job's fresh machine, which holds only the new weekend.
   --full-scope adds the completeness checks: every race in the official
   reference must be present, every finished Race / Qualifying session up to
   the latest one with data must have laps, and the mart sample sizes must
   be met. The full local build uses --full-scope. The SQL reads the setting
   with getvariable('full_scope') (unset counts as full scope, so a check run
   by hand is strict). An exception whose session isn't present is only
   reported as stale under --full-scope.

The DuckDB session time zone is set to UTC, so anything in the SQL that turns
a TIMESTAMPTZ into a date, an hour or text uses UTC, not this machine's zone.

Contacts no API: it only reads the raw files and the local database.

Run from anywhere:
    python pipeline/build.py             # load.py, then all SQL
    python pipeline/build.py --no-load   # only rerun the SQL
    python pipeline/build.py --checks-only   # only rerun the checks and the report
    python pipeline/build.py --full-scope    # the full local build: completeness checks too
    python pipeline/build.py --report-path /tmp/report.md   # report elsewhere (also $QUALITY_REPORT_PATH)
"""

import argparse
import csv
import os
import re
import sys
import time
from pathlib import Path
from datetime import datetime, timezone

import duckdb

import ingest  # same folder: reuse the repo paths
import load    # same folder: the raw-to-DuckDB load step

# --- Settings -----------------------------------------------------------------

DB_PATH = ingest.REPO_ROOT / "data" / "f1.duckdb"
SQL_DIRS = [ingest.REPO_ROOT / "sql" / "staging",   # run in this order:
            ingest.REPO_ROOT / "sql" / "models",    # staging, then models,
            ingest.REPO_ROOT / "sql" / "marts"]     # then the analysis marts

CHECK_DIR = ingest.REPO_ROOT / "sql" / "checks"
EXCEPTIONS_PATH = ingest.REPO_ROOT / "docs" / "reference" / "check_exceptions.csv"
# Where the quality report is written. Default: docs/quality_report.md (tracked,
# for the full local build). --report-path or the QUALITY_REPORT_PATH environment
# variable send it elsewhere, e.g. the daily refresh writes it to $RUNNER_TEMP so
# the run leaves no tracked file modified.
REPORT_PATH = ingest.REPO_ROOT / "docs" / "quality_report.md"
REPORT_ENV = "QUALITY_REPORT_PATH"
MAX_EXAMPLES = 3   # violating rows shown per failing check
SEVERITIES = ("FAIL", "WARN")

# Header lines every check file must have.
HEADER = re.compile(r"^--\s*(severity|description):\s*(.+?)\s*$", re.MULTILINE)

# The table a file creates: the last "CREATE OR REPLACE TABLE <name>" in it.
CREATED_TABLE = re.compile(r"CREATE\s+OR\s+REPLACE\s+TABLE\s+([A-Za-z_][A-Za-z0-9_]*)",
                           re.IGNORECASE)


# --- Helpers ------------------------------------------------------------------

def sql_files():
    """Every .sql file to run, folder by folder, in filename order."""
    return [path for folder in SQL_DIRS if folder.is_dir()
            for path in sorted(folder.glob("*.sql"))]


def created_table(sql):
    """Name of the table the SQL creates, or None if it creates none."""
    names = CREATED_TABLE.findall(sql)
    return names[-1] if names else None


def run_file(con, path):
    """Run one SQL file. Returns (table name or None, row count or None, seconds)."""
    sql = path.read_text(encoding="utf-8")
    started = time.perf_counter()
    con.execute(sql)    # a file may hold several statements; DuckDB runs them all
    seconds = time.perf_counter() - started
    table = created_table(sql)
    rows = con.execute(f"SELECT count(*) FROM {table}").fetchone()[0] if table else None
    return table, rows, seconds


def check_header(sql):
    """(severity, description) from a check file's header lines, or None for a missing one."""
    found = {key: value for key, value in HEADER.findall(sql)}
    severity = found.get("severity", "").upper()
    return (severity if severity in SEVERITIES else None), found.get("description")


def load_exceptions():
    """Rows of docs/reference/check_exceptions.csv as dicts (empty list if no file)."""
    if not EXCEPTIONS_PATH.exists():
        return []
    with EXCEPTIONS_PATH.open(newline="", encoding="utf-8") as f:
        return [row for row in csv.DictReader(f) if row.get("check")]


def matches(exception, row):
    """True if a violating row (a dict) is the one the exception describes.

    session_key must match; driver_number too, when the exception gives one.
    """
    def same(column):
        wanted = (exception.get(column) or "").strip()
        return not wanted or str(row.get(column)) == wanted
    return "session_key" in row and same("session_key") and same("driver_number")


def present_sessions(con):
    """session_keys with per-session data in this database (a drivers file)."""
    return {str(k) for (k,) in con.execute("SELECT DISTINCT session_key FROM stg_drivers").fetchall()}


def run_check(con, path, exceptions, present, full_scope):
    """Run one check file. Returns a result dict for the summary and report."""
    sql = path.read_text(encoding="utf-8")
    severity, description = check_header(sql)
    result = {"check": path.stem, "severity": severity or "FAIL",
              "description": description or "(no description)", "rows": 0, "returned": 0,
              "excepted": [], "examples": [], "error": None, "stale": []}
    if severity is None or description is None:
        result["error"] = "missing or invalid '-- severity:' / '-- description:' header"
    try:
        cursor = con.execute(sql)
        columns = [c[0] for c in cursor.description]
        rows = [dict(zip(columns, values)) for values in cursor.fetchall()]
    except duckdb.Error as error:
        result["error"] = str(error)
        return result
    mine = [e for e in exceptions if e["check"] == path.stem]
    open_rows = []
    for row in rows:
        hit = next((e for e in mine if matches(e, row)), None)
        if hit:
            result["excepted"].append((row, hit))
        else:
            open_rows.append(row)
    used = [id(e) for _, e in result["excepted"]]
    # Stale: the exception matched nothing. Outside full scope, an exception for a
    # session that isn't in this database can't match, so it isn't stale there.
    result["stale"] = [e for e in mine if id(e) not in used
                       and (full_scope or (e.get("session_key") or "").strip() in present)]
    result["rows"] = len(open_rows)          # rows not covered by an exception
    result["returned"] = len(rows)           # everything the SQL returned
    result["examples"] = open_rows[:MAX_EXAMPLES]
    return result


def status_of(result):
    """'pass', 'FAIL' or 'WARN' for one check result."""
    if result["error"]:
        return "FAIL"
    if result["rows"]:
        return result["severity"]
    return "pass"


def shown(path):
    """A path for messages: relative to the repo when inside it."""
    try:
        return str(path.relative_to(ingest.REPO_ROOT))
    except ValueError:
        return str(path)


def run_checks(con, full_scope, report_path=REPORT_PATH):
    """Run every check in sql/checks/, print a summary and write the report.

    full_scope: also run the completeness checks (see the module docstring).
    Returns the number of FAIL results (a FAIL check with rows, an error or a
    bad header).
    """
    checks = sorted(CHECK_DIR.glob("*.sql")) if CHECK_DIR.is_dir() else []
    exceptions = load_exceptions()
    known = {p.stem for p in checks}
    con.execute(f"SET VARIABLE full_scope = {'true' if full_scope else 'false'}")
    present = present_sessions(con)
    results = [run_check(con, path, exceptions, present, full_scope) for path in checks]
    unknown = [e for e in exceptions if e["check"] not in known]   # typo'd check name

    scope = "full scope" if full_scope else f"sessions present only ({len(present)})"
    print(f"\n=== Checks: {len(checks)} file(s) (pass = 0 rows), {scope} ===")
    width = max([len(r["check"]) for r in results] + [5])
    print(f"{'check':{width}}  severity  rows  excepted  status")
    for r in results:
        print(f"{r['check']:{width}}  {r['severity']:8}  {r['returned']:4}  {len(r['excepted']):8}  {status_of(r)}")
    for r in results:
        if r["error"]:
            print(f"\nERROR {r['check']}: {r['error']}")
        elif r["rows"]:
            print(f"\n{r['severity']}  {r['check']}: {r['rows']} row(s)")
            for row in r["examples"]:
                print(f"      {row}")
        for row, e in r["excepted"]:
            print(f"excepted  {r['check']} session {e['session_key']}: {e['reason'][:100]}")
        for e in r["stale"]:
            print(f"WARN  stale exception {r['check']} session {e['session_key']}: no longer matches any row")
    for e in unknown:
        print(f"WARN  exception for unknown check {e['check']!r}")

    failed = sum(status_of(r) == "FAIL" for r in results)
    warned = sum(status_of(r) == "WARN" for r in results) + sum(len(r["stale"]) for r in results) + len(unknown)
    print(f"\n{len(results) - failed - sum(status_of(r) == 'WARN' for r in results)} passed, "
          f"{failed} failed, {warned} warning(s)")
    write_report(results, unknown, scope, report_path)
    print(f"Report: {shown(report_path)}")
    return failed


def md(value):
    """A value as safe Markdown table text."""
    return str(value).replace("|", "\\|").replace("\n", " ")


def write_report(results, unknown, scope, report_path):
    """Write docs/quality_report.md: one row per check, then details."""
    counts = {s: sum(status_of(r) == s for r in results) for s in ("pass", "FAIL", "WARN")}
    stale = [(r["check"], e) for r in results for e in r["stale"]]
    lines = [
        "# Quality report",
        "",
        f"Generated {datetime.now(timezone.utc):%Y-%m-%d %H:%M} UTC by `pipeline/build.py` "
        f"from `data/f1.duckdb`. Checks are in `sql/checks/`; each returns the rows that",
        "break its rule, so 0 rows is a pass. **FAIL** stops the build; **WARN** only reports.",
        "Known exceptions are in `docs/reference/check_exceptions.csv`, each with its reason.",
        "",
        f"Scope: **{scope}** (`--full-scope` adds the completeness checks; see `pipeline/build.py`).",
        "",
        f"**{len(results)} checks: {counts['pass']} pass, {counts['FAIL']} fail, "
        f"{counts['WARN']} warn.** {sum(len(r['excepted']) for r in results)} row(s) excepted, "
        f"{len(stale) + len(unknown)} stale exception(s).",
        "",
        "Rows returned counts every row the check's SQL returned; excepted rows are",
        "listed below with their reasons, and only the rest decide the status.",
        "",
        "| Check | Severity | Description | Rows returned | Excepted | Status |",
        "|---|---|---|---:|---:|---|",
    ]
    for r in results:
        lines.append(f"| `{r['check']}` | {r['severity']} | {md(r['description'])} | "
                     f"{r['returned']} | {len(r['excepted'])} | {status_of(r)} |")

    excepted = [(r["check"], row, e) for r in results for row, e in r["excepted"]]
    lines += ["", "## Exceptions applied", ""]
    if excepted:
        lines += ["| Check | Session | Driver | Reason |", "|---|---:|---:|---|"]
        lines += [f"| `{c}` | {e['session_key']} | {e.get('driver_number') or ''} | {md(e['reason'])} |"
                  for c, row, e in excepted]
    else:
        lines.append("None.")

    problems = [r for r in results if status_of(r) != "pass"]
    lines += ["", "## Failures and warnings", ""]
    if not problems and not stale and not unknown:
        lines.append("None: every check passes.")
    for r in problems:
        lines.append(f"- **{status_of(r)}** `{r['check']}`: "
                     + (f"error: {md(r['error'])}" if r["error"] else f"{r['rows']} row(s), e.g.:"))
        lines += [f"  - `{md(row)}`" for row in r["examples"]]
    for check, e in stale:
        lines.append(f"- **WARN** stale exception `{check}` session {e['session_key']}: "
                     "it no longer matches any row; remove it from the exceptions list.")
    for e in unknown:
        lines.append(f"- **WARN** exception for unknown check `{e['check']}`.")
    report_path.parent.mkdir(parents=True, exist_ok=True)
    report_path.write_text("\n".join(lines) + "\n", encoding="utf-8")


# --- Main ---------------------------------------------------------------------

def report_path(args):
    """The report's path: --report-path, else $QUALITY_REPORT_PATH, else the default."""
    if args.report_path:
        return args.report_path.resolve()
    if os.environ.get(REPORT_ENV):
        return Path(os.environ[REPORT_ENV]).resolve()
    return REPORT_PATH


def parse_args():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[1])
    parser.add_argument("--no-load", action="store_true",
                        help="skip load.py and only rerun the SQL files")
    parser.add_argument("--full-scope", action="store_true",
                        help="also check completeness (official race list, sessions without "
                             "laps, mart sample sizes); the full local build uses this")
    parser.add_argument("--report-path", type=Path, default=None,
                        help="where to write the quality report (default: $QUALITY_REPORT_PATH "
                             "if set, else docs/quality_report.md)")
    parser.add_argument("--checks-only", action="store_true",
                        help="only run the checks (and write the report) on the current database")
    return parser.parse_args()


def run_load():
    """Rebuild data/f1.duckdb from the raw files (load.py); stop if it fails."""
    print("=== load.py ===")
    try:
        load.build()
    except Exception as error:
        sys.exit(f"Load failed, database left unchanged; SQL not run: {error}")
    print()


def main():
    args = parse_args()
    # SQL files and checks can read repo files by relative path
    # (e.g. docs/reference/official_race_results.csv), wherever this is run from.
    os.chdir(ingest.REPO_ROOT)
    files = sql_files()
    if not files:
        sys.exit("No .sql files found in " + ", ".join(str(d) for d in SQL_DIRS))
    if args.checks_only:
        con = duckdb.connect(str(DB_PATH))
        con.execute("SET TimeZone = 'UTC'")
        try:
            failed = run_checks(con, args.full_scope, report_path(args))
        finally:
            con.close()
        sys.exit(1 if failed else 0)
    if not args.no_load:
        run_load()
    print(f"=== SQL: {len(files)} file(s) into {DB_PATH.relative_to(ingest.REPO_ROOT)} ===")

    con = duckdb.connect(str(DB_PATH))
    con.execute("SET TimeZone = 'UTC'")   # dates and times in the SQL are UTC
    total_started = time.perf_counter()
    try:
        for path in files:
            name = path.relative_to(ingest.REPO_ROOT)
            try:
                table, rows, seconds = run_file(con, path)
            except duckdb.Error as error:
                sys.exit(f"FAILED {name}\n  {error}\nStopped; later files were not run.")
            result = f"{table}: {rows:,} rows" if table else "no table created"
            print(f"{str(name):40} {seconds:6.2f} s   {result}")
        print(f"\nDone: {len(files)} file(s) in {time.perf_counter() - total_started:.2f} s")
        failed = run_checks(con, args.full_scope, report_path(args))
    finally:
        con.close()
    if failed:
        sys.exit(1)


if __name__ == "__main__":
    main()
