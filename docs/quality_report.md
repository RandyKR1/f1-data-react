# Quality report

Generated 2026-12-06 19:27 UTC by `pipeline/build.py` from `data/f1.duckdb`. Checks are in `sql/checks/`; each returns the rows that
break its rule, so 0 rows is a pass. **FAIL** stops the build; **WARN** only reports.
Known exceptions are in `docs/reference/check_exceptions.csv`, each with its reason.

Scope: **full scope** (`--full-scope` adds the completeness checks; see `pipeline/build.py`).

**54 checks: 54 pass, 0 fail, 0 warn.** 2 row(s) excepted, 0 stale exception(s).

Rows returned counts every row the check's SQL returned; excepted rows are
listed below with their reasons, and only the rest decide the status.

| Check | Severity | Description | Rows returned | Excepted | Status |
|---|---|---|---:|---:|---|
| `dim_circuit_unique_key` | FAIL | dim_circuit: circuit_key is unique. | 0 | 0 | pass |
| `dim_driver_covers_all_rows` | FAIL | dim_driver: every staged driver row maps to a dim_driver row. | 0 | 0 | pass |
| `dim_driver_one_person_per_number` | FAIL | dim_driver: within a season, a driver number always means one driver_key. | 0 | 0 | pass |
| `dim_driver_unique_key` | FAIL | dim_driver: driver_key is unique. | 0 | 0 | pass |
| `dim_entry_orphans` | FAIL | dim_entry: every entry's meeting, driver and team exist in their dimensions. | 0 | 0 | pass |
| `dim_entry_race_drivers_covered` | FAIL | dim_entry: every driver in a Race's driver list has an entry for that weekend. | 0 | 0 | pass |
| `dim_entry_unique_key` | FAIL | dim_entry: (meeting_key, driver_key) is unique, and so is (meeting_key, driver_number). | 0 | 0 | pass |
| `dim_meeting_orphans` | FAIL | dim_meeting: every meeting's circuit is in dim_circuit and its year in dim_season. | 0 | 0 | pass |
| `dim_meeting_round_numbers` | FAIL | dim_meeting: Grand Prix round numbers run 1..n without gaps or repeats in each season. | 0 | 0 | pass |
| `dim_meeting_unique_key` | FAIL | dim_meeting: meeting_key is unique. | 0 | 0 | pass |
| `dim_season_era_set` | FAIL | dim_season: every season has a regulation era. | 0 | 0 | pass |
| `dim_season_unique_key` | FAIL | dim_season: year is unique. | 0 | 0 | pass |
| `dim_session_orphans` | FAIL | dim_session: every session's meeting is in dim_meeting and its year in dim_season. | 0 | 0 | pass |
| `dim_session_unique_key` | FAIL | dim_session: session_key is unique. | 0 | 0 | pass |
| `dim_team_orphans` | FAIL | dim_team: every team's season is in dim_season. | 0 | 0 | pass |
| `dim_team_unique_key` | FAIL | dim_team: team_key is unique, and so is (year, team_name). | 0 | 0 | pass |
| `drivers_per_session_match_entry` | FAIL | every Race and Qualifying driver list matches the weekend's entry list (dim_entry), both ways. | 1 | 1 | pass |
| `fct_driver_orphans` | FAIL | every driver_number in the facts and cleaned tables is in that session's driver list (stg_drivers). | 0 | 0 | pass |
| `fct_laps_clean_lap_share` | WARN | fct_laps: each session's share of clean laps is plausible (Race 0.50-0.97, Qualifying 0.20-0.50). | 0 | 0 | pass |
| `fct_laps_impossible_times` | FAIL | fct_laps: no zero, negative or physically impossible lap or sector times, and no lap beyond the garage-time / red-flag range. | 0 | 0 | pass |
| `fct_laps_orphans` | FAIL | fct_laps: every row links to dim_session, dim_meeting, dim_driver and dim_team. | 0 | 0 | pass |
| `fct_laps_unique_key` | FAIL | fct_laps: (session_key, driver_number, lap_number) is unique and never null. | 0 | 0 | pass |
| `fct_pit_stops_orphans` | FAIL | fct_pit_stops: every row links to dim_session, dim_meeting, dim_driver and dim_team. | 0 | 0 | pass |
| `fct_pit_stops_unique_key` | FAIL | fct_pit_stops: (session_key, driver_number, lap_number) is unique and never null. | 0 | 0 | pass |
| `fct_positions_orphans` | FAIL | fct_positions: every row links to dim_session, dim_meeting, dim_driver and dim_team. | 0 | 0 | pass |
| `fct_positions_unique_key` | FAIL | fct_positions: (session_key, date, driver_number) is unique and never null. | 0 | 0 | pass |
| `fct_results_one_row_per_entry` | FAIL | fct_results: every entered driver has exactly one row in the weekend's Race and Qualifying (sessions present), and every row belongs to an entry. | 0 | 0 | pass |
| `fct_results_orphans` | FAIL | fct_results: every row links to dim_session, dim_meeting, dim_driver and dim_team. | 0 | 0 | pass |
| `fct_results_points_system` | FAIL | fct_results: race points follow 25-18-15-12-10-8-6-4-2-1 for P1-P10 and 0 otherwise (no fastest-lap point). | 0 | 0 | pass |
| `fct_results_races_in_reference` | WARN | fct_results: races present but not yet in docs/reference/official_race_results.csv (add them to the reference file). | 0 | 0 | pass |
| `fct_results_status_set` | FAIL | fct_results: every row has a result_status. | 0 | 0 | pass |
| `fct_results_unique_key` | FAIL | fct_results: (session_key, driver_key) is unique and never null. | 0 | 0 | pass |
| `fct_results_winners_official` | FAIL | fct_results: every race present matches the official winner, team and lap count in docs/reference/official_race_results.csv; with --full-scope, every official race must be present too. | 0 | 0 | pass |
| `fct_starting_grid_orphans` | FAIL | fct_starting_grid: rows link to their dimensions; race key is a Race and qualifying key a Qualifying of the same meeting. | 0 | 0 | pass |
| `fct_starting_grid_unique_key` | FAIL | fct_starting_grid: (race_session_key, driver_number) is unique and never null. | 0 | 0 | pass |
| `fct_stints_orphans` | FAIL | fct_stints: every row links to dim_session, dim_meeting, dim_driver and dim_team. | 0 | 0 | pass |
| `fct_stints_unique_key` | FAIL | fct_stints: (session_key, driver_number, stint_number) is unique and never null. | 0 | 0 | pass |
| `fct_weather_orphans` | FAIL | fct_weather: every reading links to dim_session and dim_meeting. | 0 | 0 | pass |
| `fct_weather_unique_key` | FAIL | fct_weather: (session_key, date) is unique and never null. | 0 | 0 | pass |
| `fct_weather_value_ranges` | FAIL | fct_weather: every reading is within its plausible range or null (air 0-50 °C, track 5-75 °C, humidity 0-100 %, pressure 700-1100 hPa, wind 0-30 m/s and 0-360°). | 0 | 0 | pass |
| `lap_deletions_unique_key` | FAIL | lap_deletions: (session_key, date, message) is unique and never null. | 0 | 0 | pass |
| `mart_era_comparison_sample` | FAIL | mart_era_*: overtake counts add up; with --full-scope, every circuit-season has a pole time, a race-pace median from >= 100 clean top-10 laps, >= 15 starters, and an official lap count. | 0 | 0 | pass |
| `mart_teammate_gaps_sample` | FAIL | mart_teammate_gaps: each pair's sessions_compared and meets_min_sample (>= 5) match the session rows, both directions exist, and no excluded (null-position) driver is compared. | 0 | 0 | pass |
| `mart_tyre_degradation_sample` | FAIL | mart_tyre_degradation: slopes only where the sample is >= 100 laps from >= 10 stints, and always there; with --full-scope, the fuel effect rests on >= 5,000 laps and >= 5 identifiable races per season. | 0 | 0 | pass |
| `mart_unique_keys` | FAIL | marts: every mart table's key is unique and never null. | 0 | 0 | pass |
| `neutral_periods_unique_key` | FAIL | neutral_periods: (session_key, period_type, start_time) is unique and never null. | 0 | 0 | pass |
| `pit_clean_unique_key` | FAIL | pit_clean: (session_key, driver_number, lap_number) is unique and never null. | 0 | 0 | pass |
| `position_clean_unique_key` | FAIL | position_clean: (session_key, date, driver_number) is unique and never null. | 0 | 0 | pass |
| `sessions_without_laps` | FAIL | every session present (one with a driver list) has laps; with --full-scope, so does every finished Race and Qualifying session up to the latest one with data. | 1 | 1 | pass |
| `stg_unique_keys` | FAIL | staging: every stg_* table with a natural key has no duplicate or null key (key parts joined with \|\| so a null part makes the key null). | 0 | 0 | pass |
| `stints_clean_no_overlaps` | FAIL | stints_clean: no two stints of a driver share a lap, and none runs backwards, unless the driver is marked stint_reliable = false. | 0 | 0 | pass |
| `stints_clean_unique_key` | FAIL | stints_clean: (session_key, driver_number, stint_number) is unique and never null. | 0 | 0 | pass |
| `value_ranges_compounds` | FAIL | tyre compounds are in the known set (SOFT, MEDIUM, HARD, INTERMEDIATE, WET) or null; compound_raw may also be 'UNKNOWN'. | 0 | 0 | pass |
| `value_ranges_positions` | FAIL | positions, result positions and grid slots are between 1 and the weekend's field size (dim_entry count). | 0 | 0 | pass |

## Exceptions applied

| Check | Session | Driver | Reason |
|---|---:|---:|---|
| `drivers_per_session_match_entry` | 9971 | 18 | Barcelona 2025 Race: Stroll (#18) qualified but withdrew before the race, so he is in the Qualifying entry list but not in the race's drivers or results. See docs/data_quirks.md, 'A qualifier can be missing from the race files'. |
| `sessions_without_laps` | 9900 |  | Baku 2025 Qualifying: OpenF1 returns 404 for laps (six red flags, ~2 h 10 min session). Missing in the 2025 pull and still missing after --retry-no-data on 24 Nov 2026; logged in _no_data.csv. Drivers, results, grid, race control, stints, pit and weather are present. See docs/data_quirks.md, 'Baku 2025 Qualifying: no laps data'. |

## Failures and warnings

None: every check passes.
