# F1 Data Explorer: data pipeline and React app

An end-to-end data project: Python and DuckDB pull Formula 1 timing data from the OpenF1 API, clean and model it with documented, evidence-based rules, test it with automated quality checks, and export static files to a React app.
The app shows results, lap charts, weather, team radio and race control for every 2025–2026 Grand Prix race and qualifying session, without calling the API at page load.

Live app: [formula-data.vercel.app](https://formula-data.vercel.app/)

![Home page with Search](docs/images/home-search.png)

## Highlights

| | |
|---|---|
| **8–12× faster results pages** | Race and qualifying pages fully render in 0.3–0.4 s from exported files, against 3.7–3.9 s from the live API ([measurements](docs/performance.md)) |
| **45 of 45 race winners match formula1.com** | Winner, team and lap count for every 2025–2026 race, checked on every build against a [reference file](docs/reference/official_race_results.csv) |
| **99.8% of qualifying fastest laps match the official times** | 909 of 911 driver-sessions; the 2 exceptions are laps the stewards removed after the session without a deletion message |
| **54 automated quality checks** | Keys, orphans, value ranges, impossible lap times, plausibility, sample sizes; a failing check stops the build ([report](docs/quality_report.md)) |
| **65,106 laps cleaned, none deleted** | Every exclusion is a flag (pit lap, Safety Car, deleted time, outlier…); 46,684 laps remain clean |

## Architecture

```mermaid
flowchart LR
    A["OpenF1 API"] --> B["ingest.py"]
    B --> C[("Raw Parquet<br/>data/raw")]
    C --> D["load.py"]
    D --> E[("DuckDB staging<br/>stg_*")]
    E --> F["Cleaning and models<br/>dim_*, fct_*"]
    F --> G{"54 quality checks"}
    G --> H["export.py"]
    H --> I[("Static JSON<br/>public/data")]
    I --> J["React app<br/>(Vercel)"]
```

- **ingest** (`pipeline/ingest.py`): downloads the schedule and each finished session's endpoints, incrementally, paced for OpenF1's rate limits; 404s are logged, not retried forever.
- **raw Parquet** (`data/raw/`): one file per endpoint and session, exactly as the API returned it.
- **load** (`pipeline/load.py`): rebuilds `data/f1.duckdb` from the Parquet files.
- **staging** (`sql/staging/`): one table per endpoint with explicit columns, proper types, duplicates removed on the natural key, and source file and row kept.
- **cleaning and models** (`sql/models/`): cleaned stints, pit stops and positions, then dimensions and facts with every lap flag.
- **checks** (`sql/checks/`): each returns the rows that break a rule; FAIL stops the build, WARN reports.
- **export** (`pipeline/export.py`): writes one JSON file per session plus a schedule index, keeping OpenF1's field names so the app reads files and API the same way.
- **app** (`src/`): React 18 + Vite, loads local files first and falls back to the API for sessions not exported yet.

`python pipeline/build.py` runs load → staging → models → checks in one go and writes the quality report. By default the checks judge only the sessions in the database, so a partial checkout (the scheduled job's fresh machine) works; `--full-scope` adds the completeness checks (every official race present, no missing sessions) and is used for the full local build.

## Data model

A star schema in DuckDB: 7 dimensions (season, circuit, meeting, session, team, driver, and `dim_entry`, the driver's team at each weekend, since drivers change seats mid-season) and 7 fact tables (laps, results, stints, pit stops, positions, weather, starting grid). Facts link to drivers and teams through `dim_entry`, so a mid-season seat swap is handled correctly.

Full ER diagram and a table of every model's grain, key and source: [docs/data_model.md](docs/data_model.md).

## Data cleaning

Every rule is backed by evidence queried from the data first (counts, rates, exceptions grouped by cause), commented in the SQL, and documented. Rows are kept and flagged; the few removed rows are counted and explained (26 phantom stints, 5 impossible positions, 1 pit row for a car not in the session).

Main rules: pit in- and out-laps, lap 1, laps after the finish, Safety Car / VSC / red-flag laps, laps deleted by the stewards, garage time in qualifying, slow outliers, qualifying flying laps, and one `is_clean_lap` flag that combines them.

Some findings along the way:

- **Unlogged Safety Car laps, caught by the field.** Race control doesn't log every neutralization (starts behind the Safety Car at Spa 2025 and Kuala Lumpur 2026, red-flag restart laps). A lap is also flagged when the whole field's median on that lap is at least 1.25× the race's typical pace (1.40× on lap 1), far above normal racing laps (95th percentile 1.026).
- **Deletion messages are off by one in qualifying.** "LAP N DELETED" refers to OpenF1 lap N in races but lap N − 1 in qualifying: the deleted time matches lap N − 1 in 225 of 231 qualifying messages and lap N in none.
- **Pit timing during red flags is inconsistent.** For red-flag stops `pit.date` is sometimes the pit exit (Monza, Zandvoort 2026) and sometimes the entry (Monte Carlo 2026), so a date-only test missed all of Monza; stops are matched on the whole pit-lane window instead.

Rules and evidence: [docs/cleaning_rules.md](docs/cleaning_rules.md). Every data oddity found: [docs/data_quirks.md](docs/data_quirks.md).

## Data quality

Each check in `sql/checks/` is a SQL query that returns the rows breaking one rule, with a severity (FAIL stops the build, WARN only reports) and a one-line description. They cover unique and non-null keys in every table, orphan rows, drivers matching each weekend's entry list, impossible lap times, overlapping stints, value ranges, clean-lap share per session, and official race winners.

Known exceptions are listed in [docs/reference/check_exceptions.csv](docs/reference/check_exceptions.csv) with a reason (e.g. Baku 2025 qualifying, for which OpenF1 has no lap data) instead of loosening a check; an exception that stops matching is reported as stale. The checks were tested by breaking the data on purpose and confirming the build failed.

Latest results: [docs/quality_report.md](docs/quality_report.md). The raw files are also validated before loading ([docs/raw_validation_report.md](docs/raw_validation_report.md)).

## Performance

Medians from a production build, cold cache, OpenF1 blocked in local mode ([method and caveats](docs/performance.md)):

| Page | Local: results table | Local: all sections | API: results table | API: all sections | Speed-up (all sections) |
|---|---|---|---|---|---|
| Home (track list ready) | – | 303 ms | – | 781 ms | 2.6× |
| Madrid 2026 race | 287 ms | 436 ms | 2,342 ms | 3,723 ms | 8.5× |
| Marina Bay 2026 qualifying | 232 ms | 324 ms | 2,068 ms | 3,919 ms | 12.1× |

Local pages make 0 OpenF1 requests; API results pages make 13–14 and hit the rate limit 4 times each. The gain comes from fewer round trips and no rate-limit waits, not smaller downloads.

## Screenshots

Production build with every OpenF1 request blocked.

**Race results** (Madrid 2026): classification, lap-time chart, weather, longest stints, team radio, race control

![Race results page](docs/images/race-results.png)

**Qualifying results** (Marina Bay 2026): Q1–Q3 times, sector chart, weather, team radio, race control

![Qualifying results page](docs/images/qualifying-results.png)

## How to run it

Requirements: Node.js 18+ and npm, Python 3.10+, bash.

**Run the app** (uses the exported data already in `public/data`, no API calls):

```bash
git clone https://github.com/RandyKR1/f1-data-react.git
cd f1-data-react
npm install
npm run dev          # http://localhost:5173
# or a production build:
npm run build && npm run preview
```

**Rebuild the data from scratch** (`data/` isn't in the repo). The download makes about 900 OpenF1 requests and takes roughly half an hour, paced at one request every 2.1 s:

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r pipeline/requirements.txt
python pipeline/ingest.py --year 2025,2026 --session-name Race,Qualifying
python pipeline/validate_raw.py --year 2025,2026 --session-name Race,Qualifying
python pipeline/build.py --full-scope   # load, staging, models, all checks; exits 1 if a FAIL check fails
python pipeline/export.py    # writes public/data (only new or changed sessions)
```

**After a new race weekend** (from an existing checkout with `data/`; sessions are fetched once they're 24 h old):

```bash
source .venv/bin/activate
python pipeline/ingest.py --year 2026 --session-name Race,Qualifying   # only new sessions
python pipeline/build.py --full-scope
python pipeline/export.py
git add public/data && git commit -m "Add <Grand Prix> data"
```

On a fresh checkout without `data/` (e.g. a scheduled job), add `--skip-exported` to the ingest command so already-exported sessions aren't downloaded again, and run `build.py` without `--full-scope`: the checks then judge only the sessions downloaded. A new race that isn't in `docs/reference/official_race_results.csv` yet shows as a warning.

The app reads local files by default; set `VITE_DATA_SOURCE=api` in `.env.local` to use the live API instead (see `.env.example`). OpenF1 is unavailable during live F1 sessions.

## How it stays current

A GitHub Actions workflow ([`.github/workflows/daily-refresh.yml`](.github/workflows/daily-refresh.yml)) runs every day at 08:00 UTC on a fresh machine:

1. Downloads this season's Race and Qualifying sessions that aren't exported yet (`ingest.py --skip-exported`).
2. Builds and checks them (`build.py`, judging only the sessions downloaded).
3. Exports them (`export.py`).
4. Commits `public/data` to `main` as a bot, only if something changed, with a message naming the new sessions. If Vercel deploys from `main`, the push publishes it.

If any check fails, the run fails and nothing is committed; the run's quality report is attached as an artifact. The workflow can also be started by hand from the Actions tab (**Daily data refresh → Run workflow**), optionally with `session_keys` to force a re-download of specific sessions.

GitHub pauses scheduled workflows after 60 days without repository activity, and the gap between the last 2026 race and the 2027 opener is longer than that, so the workflow may need re-enabling in the Actions tab before the 2027 season. Details, failure handling and the manual run: [docs/daily_refresh.md](docs/daily_refresh.md).

## Project status

Building and testing are complete: ingest, cleaning, models, checks, export and the app. The analysis is in progress and will answer three questions:

1. **Tyre degradation:** how much time does each compound lose per lap of age, once fuel burn is taken out?
2. **Teammate gaps:** how far apart are teammates in qualifying, pair by pair and season by season?
3. **2025 vs 2026:** on the same circuits, how did the new 2026 cars change pole times, race pace, pit stops and overtaking?

(The tables in `sql/marts/` are prototypes built to test the pipeline, not the final analysis.)

## Tools

Python (pandas, PyArrow, requests) · DuckDB and SQL · Parquet · React 18, Vite, React Router, Bootstrap, Recharts, Framer Motion · Playwright (browser tests and screenshots) · Vercel.

## Credits

- Data: [OpenF1](https://openf1.org/), a free, open API of Formula 1 timing data.
- Official results reference: [formula1.com](https://www.formula1.com/en/results) race results (2025 and 2026).
- This is an unofficial project, not associated with Formula 1, the FIA or any team. F1, FORMULA 1 and related marks are trademarks of Formula One Licensing B.V. No F1 or team logos are used.
