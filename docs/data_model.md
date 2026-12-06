# Data model

The modelled tables in `data/f1.duckdb`, built by `python pipeline/build.py`
(raw Parquet → `raw_*` → `sql/staging/` → `sql/models/`, then the checks in
`sql/checks/`). The rules behind every table are in `docs/cleaning_rules.md`;
the data's oddities are in `docs/data_quirks.md`; the latest check results
are in `docs/quality_report.md`.

## How the tables connect

Dimensions describe *who, where and when*; facts hold the events. Driver-level
facts reach the driver and team through `dim_entry`: the driver's team **that
weekend** (drivers change seats mid-season).

```mermaid
erDiagram
    dim_season  ||--o{ dim_meeting : "year"
    dim_season  ||--o{ dim_team    : "year"
    dim_circuit ||--o{ dim_meeting : "circuit_key"
    dim_meeting ||--o{ dim_session : "meeting_key"
    dim_meeting ||--o{ dim_entry   : "meeting_key"
    dim_driver  ||--o{ dim_entry   : "driver_key"
    dim_team    ||--o{ dim_entry   : "team_key"

    dim_session ||--o{ fct_laps          : "session_key"
    dim_session ||--o{ fct_results       : "session_key"
    dim_session ||--o{ fct_stints        : "session_key"
    dim_session ||--o{ fct_pit_stops     : "session_key"
    dim_session ||--o{ fct_positions     : "session_key"
    dim_session ||--o{ fct_weather       : "session_key"
    dim_session ||--o{ fct_starting_grid : "race_session_key, qualifying_session_key"
    dim_session ||--o{ neutral_periods   : "session_key"
    dim_session ||--o{ lap_deletions     : "session_key"

    dim_driver ||--o{ fct_laps          : "driver_key"
    dim_driver ||--o{ fct_results       : "driver_key"
    dim_driver ||--o{ fct_stints        : "driver_key"
    dim_driver ||--o{ fct_pit_stops     : "driver_key"
    dim_driver ||--o{ fct_positions     : "driver_key"
    dim_driver ||--o{ fct_starting_grid : "driver_key"
    dim_team   ||--o{ fct_laps          : "team_key"
    dim_team   ||--o{ fct_results       : "team_key"
    dim_team   ||--o{ fct_stints        : "team_key"
    dim_team   ||--o{ fct_pit_stops     : "team_key"
    dim_team   ||--o{ fct_positions     : "team_key"
    dim_team   ||--o{ fct_starting_grid : "team_key"

    dim_season {
        int year PK
        text regulation_era
    }
    dim_circuit {
        int circuit_key PK
        text circuit_short_name
        list locations
        list meeting_names
    }
    dim_meeting {
        int meeting_key PK
        int year FK
        int circuit_key FK
        int round_number
        bool is_testing
    }
    dim_session {
        int session_key PK
        int meeting_key FK
        text session_name
        timestamp local_start
        date local_date
    }
    dim_team {
        text team_key PK "year_slug"
        int year FK
        text team_name
        text team_colour
    }
    dim_driver {
        text driver_key PK "slug of name"
        text name_acronym
        list numbers_by_year
    }
    dim_entry {
        int meeting_key PK, FK
        text driver_key PK, FK
        text team_key FK
        int driver_number
    }
    fct_laps {
        int session_key PK, FK
        int driver_number PK
        int lap_number PK
        text driver_key FK
        text team_key FK
        double lap_duration
        bool is_clean_lap
    }
    fct_results {
        int session_key PK, FK
        text driver_key PK, FK
        text team_key FK
        int position
        text result_status
    }
    fct_stints {
        int session_key PK, FK
        int driver_number PK
        int stint_number PK
        text compound
        bool stint_reliable
    }
    fct_pit_stops {
        int session_key PK, FK
        int driver_number PK
        int lap_number PK
        double lane_duration
        bool is_red_flag_stop
    }
    fct_positions {
        int session_key PK, FK
        timestamptz date PK
        int driver_number PK
        int position
    }
    fct_weather {
        int session_key PK, FK
        timestamptz date PK
        bool rainfall
    }
    fct_starting_grid {
        int race_session_key PK, FK
        int driver_number PK
        int qualifying_session_key FK
        int grid_position
    }
    neutral_periods {
        int session_key PK, FK
        text period_type PK
        timestamptz start_time PK
        timestamptz end_time
    }
    lap_deletions {
        int session_key FK
        timestamptz date
        int matched_lap
        text action
    }
```

## Every model

| Model | Layer | Grain | Key | Built from | Purpose |
|---|---|---|---|---|---|
| `dim_season` | dimension | season | `year` | stg_meetings | Regulation era ('2022-2025' / '2026+'), counts of Grands Prix |
| `dim_circuit` | dimension | circuit | `circuit_key` | stg_meetings | Every location and meeting name a circuit has had (Monaco / Monte Carlo) |
| `dim_meeting` | dimension | meeting | `meeting_key` | stg_meetings | Grand Prix weekends and testing; `round_number` |
| `dim_session` | dimension | session | `session_key` | stg_sessions, stg_laps | Sessions with local start time and date; `is_sprint`, `has_lap_data` |
| `dim_team` | dimension | team per season | `team_key` (`<year>_<slug>`) | stg_drivers | Team names and colours per season |
| `dim_driver` | dimension | driver (person) | `driver_key` (slug of name) | stg_drivers | Stable driver identity across seasons and number changes |
| `dim_entry` | dimension (bridge) | driver per weekend | `(meeting_key, driver_key)` | Qualifying stg_drivers | Who drove for which team each weekend; links facts to driver and team |
| `fct_laps` | fact | driver × lap × session | `(session_key, driver_number, lap_number)` | stg_laps + supporting models | Every lap with tyre, pit, neutralization, deletion and clean-lap flags |
| `fct_results` | fact | entered driver × session | `(session_key, driver_key)` | dim_entry, stg_session_result | Complete classification with one `result_status`; grid and places gained |
| `fct_stints` | fact | driver × stint × session | `(session_key, driver_number, stint_number)` | stints_clean | Tyre stints with length and tyre age; `stint_reliable` |
| `fct_pit_stops` | fact | pit-lane pass | `(session_key, driver_number, lap_number)` | pit_clean | Pit and stop durations; `is_red_flag_stop` |
| `fct_positions` | fact | position update | `(session_key, date, driver_number)` | position_clean | Live running order over time |
| `fct_weather` | fact | weather reading | `(session_key, date)` | stg_weather | Track weather about once a minute |
| `fct_starting_grid` | fact | driver × race grid | `(race_session_key, driver_number)` | stg_starting_grid | Grid slots, linked from the qualifying session to its race |
| `neutral_periods` | supporting | SC / VSC / red-flag period | `(session_key, period_type, start_time)` | stg_race_control | Feeds the neutralization flags and `is_red_flag_stop` |
| `lap_deletions` | supporting | deletion / reinstatement message | `(session_key, date, message)` | stg_race_control | Parsed lap deletions matched to laps; feeds `is_deleted` |
| `stints_clean` | cleaned | driver × stint × session | `(session_key, driver_number, stint_number)` | stg_stints | Stray and zero-length stints removed, DNF last stints extended, garbled drivers marked |
| `pit_clean` | cleaned | pit-lane pass | `(session_key, driver_number, lap_number)` | stg_pit | Pit rows for cars not in the session removed |
| `position_clean` | cleaned | position update | `(session_key, date, driver_number)` | stg_position | Impossible positions removed |

Analysis marts (`sql/marts/`, built after the models), PROTOTYPE:

> **PROTOTYPE — built as a pipeline test, not the final analysis.** These marts
> exercise the pipeline end to end (models → marts → checks) and keep building,
> with their checks, for that purpose. The real analysis SQL will be written
> separately once building and testing are complete; nothing here is exported
> to the app. Their numbers and sanity checks are not findings.

| Model | Layer | Grain | Key | Built from | Purpose |
|---|---|---|---|---|---|
| `mart_fuel_effect` | mart | season | `year` | fct_laps | Fuel (race-progress) effect in s/lap, used to correct degradation |
| `mart_tyre_degradation` | mart | season × circuit × compound | `(year, circuit_key, compound)` | fct_laps, dim_session, mart_fuel_effect | Tyre degradation slopes, raw and fuel-corrected |
| `mart_teammate_gaps_by_session` | mart | driver × Qualifying session | `(session_key, driver_key)` | dim_entry, fct_laps, fct_results | Gap to the teammate in the highest part both reached |
| `mart_teammate_gaps` | mart | pair × season | `(year, team_key, driver_key, teammate_key)` | mart_teammate_gaps_by_session | Median qualifying gap per pair |
| `mart_era_circuit_season` | mart | circuit × season | `(circuit_key, year)` | fct_results, fct_laps, fct_pit_stops, stg_overtakes, neutral_periods | Pole, race pace, pit stops, overtakes per circuit and season |
| `mart_era_comparison` | mart | circuit × pair of seasons | `(circuit_key, year_a, year_b)` | mart_era_circuit_season | Change between any two seasons; layout-change flag |

Staging (`stg_*`, `sql/staging/`) has one table per raw endpoint, with types
cleaned and duplicates removed; see `docs/cleaning_rules.md`.

## What the app reads

`pipeline/export.py` writes the app's static files from these models:
`dim_session` / `dim_meeting` (session, meeting, index.json), `fct_laps`,
`stints_clean`, `fct_results`, `fct_weather`, `fct_positions`, plus
`stg_drivers`, `stg_race_control` and `stg_team_radio`, which need no cleaning
and have no session-level model. The JSON keeps OpenF1's field names, value
formats and row order, so the app reads the files exactly as it reads the API.
