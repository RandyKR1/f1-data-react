# Cleaning rules (Step 2 reference)

Every rule applied when building the modelled tables in `data/f1.duckdb`,
with the data evidence behind it. The SQL files carry the same reasoning in
comments. Raw data (`data/raw/`, the `raw_*` tables) is never changed.
Evidence was measured on 27 November 2026 (2025-2026 Race and Qualifying).

How rules are added: see "Cleaning conventions" in `CLAUDE.md`. Background on
the data itself: `docs/data_quirks.md`.

## Build

`python pipeline/build.py` runs `load.py` (raw Parquet → `raw_*` tables), then
every file in `sql/staging/` and then `sql/models/`, each in filename order.
`--no-load` reruns only the SQL; `--checks-only` reruns only the quality
checks and the report; `--full-scope` adds the completeness checks (the full
local build uses it; see "Partial data" below). The DuckDB session runs in UTC. After the SQL it runs
the checks in `sql/checks/` and writes `docs/quality_report.md` (see "Step 4:
quality checks" below); a FAIL check stops the build with exit status 1.

| Layer | Tables |
|---|---|
| Staging (01-13) | `stg_sessions`, `stg_meetings`, `stg_drivers`, `stg_laps`, `stg_stints`, `stg_pit`, `stg_session_result`, `stg_starting_grid`, `stg_weather`, `stg_race_control`, `stg_position`, `stg_team_radio`, `stg_overtakes` |
| Models (10-20) | `neutral_periods`, `stints_clean`, `pit_clean`, `position_clean`, `lap_deletions`, `fct_laps` |

Reference sessions, used to report flag counts on every change:

| session_key | Session |
|---|---|
| 9693 | 2025 Melbourne Race (wet, garbled stints) |
| 9939 | 2025 Spa-Francorchamps Race (start behind the Safety Car) |
| 11361 | 2026 Monza Race (SC, red flag, VSC) |
| 11369 | 2026 Madrid Race (VSC) |
| 11384 | 2026 Marina Bay Qualifying (`position = "RT"`) |

## Rows removed (all of Step 2)

| Table | From | Removed | Why |
|---|---|---|---|
| all `stg_*` | raw | 0 | Duplicates on the natural key (none exist today) |
| `stints_clean` | `stg_stints` 7,002 | 26 → 6,976 | 12 stints for cars not in the session (Spielberg 2025 Qualifying); 14 zero-length stints (`lap_end = lap_start − 1`) |
| `pit_clean` | `stg_pit` 4,376 | 1 → 4,375 | Car #236, Mexico City 2026 Qualifying: not in any session's drivers |
| `position_clean` | `stg_position` 78,339 | 5 → 78,334 | P23 in 22-car races, each replaced by a valid position at the same instant |
| `fct_laps` | `stg_laps` 65,106 | 0 | Laps are only flagged, never removed |

Left as they are: the race-control lap-0 message (1 row, Melbourne 2026
Race, "PINK HEAD PADDING MATERIAL MUST BE USED"). Pre-start messages can carry
lap 0; it's correct, and nothing filters on race-control lap numbers below 1.

## Staging (`sql/staging/`, one table per raw table)

Staging only cleans types and duplicates; no business logic.

| Rule | Tables | Evidence |
|---|---|---|
| Deduplicate on the natural key with `QUALIFY ROW_NUMBER()`, keeping the first row by `source_file`, then load order | all | Raw is stored file by file, so a key could repeat if a file is saved twice. 0 duplicates today. |
| `stg_race_control` has no natural key; only rows identical in every column are removed | race_control | `(session_key, date)` repeats 588 times; `driver_number` is null for 7,309 track-wide messages; even `(session_key, date, category, message)` repeats once (two rows differing only in `lap_number`). |
| Natural keys of the other event tables | weather `(session_key, date)`; position and team_radio `(session_key, date, driver_number)`; overtakes `(session_key, date, overtaking, overtaken)`; pit `(session_key, driver_number, lap_number)` | Each checked unique with no nulls on all raw rows. |
| Date columns cast to `TIMESTAMPTZ`; `gmt_offset` to `INTERVAL` | all with dates | ISO 8601 text with a UTC offset; every cast checked equal to the raw text. |
| Folder-only `year` columns dropped | per-session tables | They come from the folder name, not the API. Take the year from `stg_sessions`. |
| `compound = 'UNKNOWN'` → NULL | stints | Literal placeholder for "no compound recorded" (2 rows: Montréal 2026 Qualifying #81, Mexico City 2026 Race #18). |
| `rainfall` 0/1 → BOOLEAN | weather | Only 0 and 1 occur (10,637 / 496). |
| `pit_duration` dropped | pit | Deprecated by OpenF1 and equal to `lane_duration` in every row. |
| `session_result` JSON text decoded by `session_type` into typed columns (`position`, `position_status`, race `duration_seconds` / `gap_seconds` / `laps_behind`, qualifying `q1-q3_seconds` / `q1-q3_gap_seconds`); original text kept as `*_raw` | session_result | Inventory of all 1,877 rows (`data_quirks.md`, "session_result odd rows"). Checked against an independent JSON parse: 7,194 values, 0 lost, 0 different. |

## `neutral_periods` (`sql/models/10_neutral_periods.sql`)

One row per Safety Car, VSC or red-flag period (102 rows: SC 33, VSC 38, RED 31,
of which 26 are in qualifying). Key `(session_key, period_type, start_time)`.

| Rule | Evidence |
|---|---|
| SC: from "SAFETY CAR DEPLOYED" to the leader's start of the lap after "SAFETY CAR IN THIS LAP" (the restart) | Same wording both seasons (deployed 17 / 16, in 16 / 13). The Safety Car comes in at the end of the announced lap. |
| VSC: from "VIRTUAL SAFETY CAR DEPLOYED" (2025) / "VSC DEPLOYED" (2026) to the "TRACK CLEAR" after the ENDING message (within 60 s), else the ENDING message | The wording changed between seasons (13 / 25 deployments). TRACK CLEAR follows ENDING by 11 s at Monza and Madrid 2026. |
| RED: from `flag = 'RED'` or a message starting "RED FLAG - " to the next "SESSION STARTED" (else "SESSION FINISHED") | 2025 races and all qualifying use `flag = 'RED'`; 2026 races log only "RED FLAG - RACE SUSPENDED" (4), with no flag value. Several red-flag messages before one resumption form one period. |
| A period with no end message ends at the first of: red flag, (for a VSC) Safety Car, chequered flag | Monza 2026: SC on lap 3, red flag 54 s later. 3 SCs end with a red flag, 1 at the chequered flag, 1 VSC with an SC. |
| `start_lap` / `end_lap` from the messages' lap_number; null in qualifying and for red flags before the race started | Spa 2025's red flag was before lap 1. |

## `stints_clean` (`sql/models/12_stints_clean.sql`)

One row per driver per stint; key `(session_key, driver_number, stint_number)`.

Checks on `stg_stints` before any rule: cars not in the session 12 (Spielberg
2025 Qualifying); zero-length 14 (Monaco 2025 4, Melbourne 2025 4, Monte Carlo
2026 3, Kuala Lumpur 2026 2, Montréal 2026 1; mostly "stint 1: laps 1-0", a
tyre change on the grid); backwards 1 (Melbourne 2025 #30, laps 3-1);
overlapping 1 driver (Melbourne 2025 #30, stints 2 and 4); gaps, first stint
not on lap 1, null lap ranges: none.

| Rule | Evidence |
|---|---|
| Remove stints for cars not in the session's drivers (12) | Numbers 2-25 in Spielberg 2025 Qualifying that aren't driver numbers. |
| Remove zero-length stints (14) | They cover no lap. |
| Extend a DNF driver's last stint by one lap when it ends exactly one lap before their last recorded lap; `lap_end_raw` keeps OpenF1's value, `lap_end_inferred = true` | OpenF1 leaves a retiring driver's final lap out of every stint: 117 laps, one per such DNF driver. |
| `stint_reliable = false` for every stint of a driver whose stints are still garbled: (a) a backwards stint, (b) two stints sharing a lap, or (c) in races, two or more stint changes in laps 1-3 not all backed by a pit in-lap on the lap before. Nothing is repaired | (c) separates the wet-start garbling (one-lap "stints" on laps 1-3, jumping tyre ages, pit rows that don't line up) from genuine early double stops backed by pit rows on both laps (Baku 2025 #31, Spa 2026 #6, Kuala Lumpur 2026 #11). Result: 26 drivers, all in Melbourne 2025 (17) and Kuala Lumpur 2026 (9). Not used: "compound change without a pit stop", which is confounded by missing or mis-numbered pit data (Miami 2025, Melbourne 2026) and Spa 2025's lap-1 compound records. |

## `pit_clean` and `position_clean` (`sql/models/13_…`, `14_…`)

| Rule | Evidence |
|---|---|
| `pit_clean`: remove pit rows for cars not in the session's drivers (1) | #236, Mexico City 2026 Qualifying (lap 1, lane 40.4 s). |
| `position_clean`: remove positions larger than the session's number of drivers, or for cars not in the session (5) | 5 rows of P23 in 22-car races (Melbourne 2026 #27, Monte Carlo 2026 #43 and #16, Barcelona 2026 #55, Marina Bay 2026 #10), each replaced by a valid position for the same driver at the same instant. No rows for cars outside the session. |

## `lap_deletions` (`sql/models/15_lap_deletions.sql`)

One row per lap-deletion or reinstatement message (1,152: 1,145 deletions,
7 reinstatements), parsed and matched to an OpenF1 lap.

| Rule | Evidence |
|---|---|
| Parse driver (number, or the 3-letter code looked up in the session's drivers), deleted time (M:SS.mmm → s) and lap number from the message | All 1,152 messages give a driver; 901 a time; 1,105 a lap. |
| Races: the message's "LAP N" is OpenF1 lap N | The deleted time equals lap N's duration for 646 of 649 messages; the offence clock time falls in lap N for 701 of 712. |
| Qualifying: the message's "LAP N" is OpenF1 lap N − 1 | The time equals lap N−1's duration for 225 of 231 messages, and never lap N's; the offence time falls in lap N−1 for 351 messages, in lap N for none. |
| Prefer the lap whose duration equals the deleted time if the lap-numbered lap disagrees; use the time alone when there's no lap number | No message with a lap number needed this; 16 qualifying messages without a lap number match by time. |
| Reinstatements match through the deletion they undo (same driver, same time or lap, earlier) | Leclerc set 1:40.101 on laps 26 and 38 at Las Vegas 2026; the reinstatement undoes the lap-38 deletion. All 7 resolve. |
| Unmatched deletions aren't flagged | 35 of 1,145 (96.9% matched): 23 qualifying messages with neither a lap number nor a time (14 double yellow, 9 "NEXT LAP PIT"), 10 at Baku 2025 Qualifying (no lap data), 2 at Miami 2025 Race (laps 16-17 missing). |

## `fct_laps` (`sql/models/40_fct_laps.sql`)

One row per driver per lap per session: always exactly the rows of
`stg_laps` (65,106), with the key `(session_key, driver_number, lap_number)`
unique. Every join is on a key that is unique on the joined side.

### Context columns

| Column | Rule | Evidence |
|---|---|---|
| `year`, `session_name`, `session_type`, `meeting_key` | From `stg_sessions` on `session_key` | Every lap matches a session. |
| `name_acronym`, `team_name`, `team_colour` | From `stg_drivers` on `session_key` AND `driver_number` | Driver numbers are only unique within a session. Every lap matches a driver. |
| `lap_end_time` | `date_start + lap_duration` (null if either is null) | Named `_time` so it isn't confused with a stint's `lap_end` (a lap number). |
| `stint_number`, `compound`, `tyre_age_on_lap`, `stint_match_count` | From `stints_clean`: a stint matches when `lap_start <= lap_number <= lap_end`; columns filled only when exactly one stint matches | Laps matching 0 stints: 120 → 3 after `stints_clean` (Norris Melbourne 2025 lap 58, beyond the official count; Piastri Melbourne 2026, DNS with no stints; Bearman Imola 2025 Qualifying lap 9). All 132 DNF drivers' final laps now match. 1 lap matches 2 (Melbourne 2025 #30 lap 2, marked unreliable). |
| `stint_reliable` | `stints_clean.stint_reliable` for the driver; null for a driver with no stints | 1,415 laps unreliable (Melbourne 2025 925, Kuala Lumpur 2026 490). Filter on it when using compound or tyre age. |
| `qualifying_part` | Qualifying: the `qualifying_phase` of the latest race-control message at or before the lap's end (Q1 before the first one) | — |

### Lap-position flags

| Column | Rule | Evidence |
|---|---|---|
| `is_pit_out_lap` | Kept exactly as OpenF1 sends it | — |
| `is_pit_in_lap` | Races: the lap matches a `pit_clean` row (rows with no `lane_duration` excluded). Qualifying, and sessions with no pit data: null (unknown) | Races: `pit.lap_number + 1` is a pit-out lap for 99.5% (2025) / 97.9% (2026) of pit rows; the 22 exceptions are explained (missing laps, Safety Car stops, mis-numbered rows, pit-lane starts). The 9 pit-lane starts are the only race pit rows with no `lane_duration`. Qualifying: the pit row's own lap is the out-lap (94.8% / 81.2%), so the in-lap rule doesn't hold. |
| `is_pit_lap` | `is_pit_in_lap OR is_pit_out_lap` (three-valued: null where the in-lap is unknown and the lap isn't an out-lap) | — |
| `is_lap1` | Race (incl. sprint) lap 1 only; false in qualifying | Race lap 1 is the standing start (median 100.7 s against 98.1 s on lap 2). In qualifying all 918 lap 1s are garage out-laps, 808 with no time. |
| `is_after_finish` | Race: lap starts at or after the last chequered flag, OR `lap_number > number_of_laps` for a driver still running at the end (not DNF/DNS/DSQ). Qualifying: starts at or after the last chequered flag | `lap_number > number_of_laps` alone marks 132 DNF retirement laps and 11 DNS laps, and in qualifying counts in/out laps (misses 240) and is 0 for deleted times (69). The chequered flag alone misses cool-down laps starting within a second of the flag (whole-second race-control times; Spa 2026 #12 lap 45). Norris Melbourne 2025 lap 58 is flagged by both. |

### Neutralization flags

| Column | Rule | Evidence |
|---|---|---|
| `is_sc_lap`, `is_vsc_lap`, `is_red_flag_lap` | The lap overlaps a `neutral_periods` period in time (SC/VSC end + 1 s for whole-second times; red flags end exactly at the resumption), or (races) its lap number is in the period's lap range | Lap 1s with no `date_start` (70) get their end from the next lap's start and their start from end − duration. Time overlap also catches lapped cars, whose lap N runs later than the leader's (Monza 2026 lap 27 VSC for 10 lapped cars). |
| `is_field_slow` | Races: field median of non-pit laps on this lap number ≥ 1.25 × the session's typical pace (lap 1: ≥ 1.40), with ≥ 5 timed laps, AND this lap ≥ the same threshold or untimed | Field-median ratio outside logged periods: median 1.000, 95th percentile 1.026. In logged SC periods: 5th percentile ~1.19, median 1.45. Normal lap 1s: 1.07–1.28, next 1.78. Wet laps 1.12–1.21 stay below. The own-lap condition stops late-race VSCs on lapped cars from flagging the leaders' racing laps. Adds Spa 2025 laps 1-4 and Kuala Lumpur 2026 laps 1-2 (starts behind the SC) and red-flag restart laps (Monza 2026 5-6, Zandvoort 2026 4, Mexico City 2026 47, Monte Carlo 2026 70). 1 false positive: an untimed lap (Barcelona 2026 #12 lap 62). |
| `is_neutralized` | `is_sc_lap OR is_vsc_lap OR is_red_flag_lap OR is_field_slow` | — |

### Validity and pace flags

| Column | Rule | Evidence |
|---|---|---|
| `is_deleted` | The lap's latest matched action in `lap_deletions` is a deletion | 1,065 laps. Qualifying validation: each driver's fastest non-deleted lap equals their best official Q time for 909 of 911 driver-sessions (99.8%; 98.7% ignoring deletions). The 2 differences were invalidated without a deletion message: Hülkenberg, Sakhir 2025 (Q2 laps void after his Q1 lap was deleted post-session) and Bearman, Imola 2025 (lap ending at the red flag, "UNDER REVIEW"). |
| `is_garage_time` | Qualifying: `lap_duration >= 2.15 ×` the session's fastest lap | Ratio to session best: flying laps 1.00–1.10, out/in/cool-down laps tail off from 1.3, garage laps form a second group from ~2.3 to ~1,500 s; the trough is at 2.15–2.20 (9 and 11 laps per 0.05 bin vs 18–52 around it). 2,962 laps; 388 aren't caught by the pit flags (Melbourne 2025 73 of its 74 long unmarked laps, Montréal 2025 73, Melbourne 2026 64, Montréal 2026 60, Monaco 2025 54, Monte Carlo 2026 53, others 5). |
| `is_outlier` | Races, among laps not excluded by another flag (timed, not pit, lap 1, after finish, neutralized or deleted): `lap_duration >= 1.12 ×` the median of the same driver's such laps in the same stint | 42,379 such laps: median ratio 1.000, 99th percentile 1.043. Per 0.01 bin the count falls 403 (1.03) … 5 (1.11), 3 (1.12), then a flat sparse tail (11, 3, 6, 8, 2 … to 1.85): the cut is at that minimum. 59 laps: yellow-flag incidents, blue-flag traffic, wet early-stint laps. |
| `is_flying_lap` | Qualifying: timed, not pit, not garage time, and `lap_duration < 1.07 ×` the fastest non-deleted lap of the same `qualifying_part`. False in races | Ratio to the part's best: per 0.01 bin 512 (1.02), 216, 108, 76, 43, then 38 at 1.07, flat to 1.10 (57, 43, 42), and in-laps / cool-down laps build up from 1.11. The part is the reference because the track changes between parts: against the session's best, official Q times reach 1.171 (São Paulo 2026, wet); against their part's best, 2,012 of the 2,022 official times that appear as laps are within 1.06, and 2,020 are flagged flying. The 2 not flagged: Bearman, Las Vegas 2026 Q1 (1.141; no position in the result) and Bortoleto, São Paulo 2026 Q1 (1.117, wet). 4,461 laps. |
| `is_clean_lap` | Timed AND not pit AND not lap 1 AND not after finish AND not neutralized AND not deleted AND not garage time AND not outlier AND (in qualifying) a flying lap. Compound not required | Each condition is commented in the SQL. |

### Sanity check (end of Step 2)

| | Laps | Clean | Share |
|---|---|---|---|
| Race 2025 | 26,265 | 22,299 | 84.9% |
| Race 2026 | 24,615 | 20,021 | 81.3% |
| Qualifying 2025 | 7,129 | 2,219 | 31.1% |
| Qualifying 2026 | 7,097 | 2,145 | 30.2% |

| Reference session | Laps | Clean | Share |
|---|---|---|---|
| 9693 Melbourne 2025 Race | 928 | 554 | 59.7% |
| 9939 Spa-Francorchamps 2025 Race | 879 | 734 | 83.5% |
| 11361 Monza 2026 Race | 1,055 | 877 | 83.1% |
| 11369 Madrid 2026 Race | 1,109 | 983 | 88.6% |
| 11384 Marina Bay 2026 Qualifying | 363 | 114 | 31.4% |

Race exclusions by first reason: neutralized 42.6%, pit 38.0%, lap 1 10.1%,
deleted 6.9%, no time 1.7%, outlier 0.7%. Qualifying clean laps are flying
laps only (0 clean laps that aren't flying). Madrid 2026: median clean lap per
driver against finishing position has a Spearman rank correlation of 0.926.

## Step 3: dimensions (`sql/models/29_…` to `36_…`)

Built after `fct_laps`; checked by the queries in `sql/checks/` (each returns
the rows breaking a rule, so zero rows means pass; `build.py` exits with
status 1 if any fails).

| Table | Grain / key | Rules and evidence |
|---|---|---|
| `dim_season` (5) | year | `regulation_era`: '2022-2025' (ground-effect era, from 2022) or '2026+' (new chassis and power-unit rules). Counts of Grands Prix, cancelled and testing meetings. |
| `dim_circuit` (28) | circuit_key | Lists every `location` and meeting name the circuit has had (e.g. 22: Monaco / Monte Carlo; 63: Sakhir / Bahrain). `circuit_short_name` is the same in every meeting of a circuit. |
| `dim_meeting` (126) | meeting_key | `round_number` counts Grands Prix in date order per season; null for testing (meeting name contains "Testing") and cancelled meetings. Checked to run 1..n per season (2025: 24; 2026: 23 incl. Qatar and Abu Dhabi to come). |
| `dim_session` (619) | session_key | `local_start` / `local_date` = UTC start + `gmt_offset` (Las Vegas 2025: 22 Nov local, 23 Nov UTC). `is_sprint` for 'Sprint' / 'Sprint Qualifying'. `has_lap_data`. |
| `dim_team` (21) | team_key = `<year>_<slug(team_name)>` | One row per team per season (names change: Kick Sauber → Audi). `team_colour` is the season's most common value: OpenF1 changed every 2025 team's colour mid-season. |
| `dim_driver` (26) | driver_key = `slug(first_name + last_name)` | Within a season, `(year, driver_number)` is one person; across seasons numbers change (Norris #4 → #1, Verstappen #1 → #3). Names differ only in accents (Câmara / Camara, #51 2026), which the slug strips; display names prefer the accented spelling. Codes are stable here but reused across eras (MSC), so not the key. |
| `dim_entry` (942) | (meeting_key, driver_key) | From each weekend's Qualifying driver list, so a driver missing from the race files still has an entry (Stroll, Barcelona 2025). No race driver is missing from its Qualifying list. Holds the team that weekend (see the mid-season moves in `data_quirks.md`). |

`slug()` (macro in `29_macros.sql`): accents stripped, lower case, runs of
other characters → one underscore.

## Step 3: fact tables (`sql/models/40_…` to `45_…`)

Every fact links to the dimensions by `session_key` (→ `dim_session`),
`meeting_key` (→ `dim_meeting`) and, for driver-level facts, `driver_key` and
`team_key` from `dim_entry` on `(meeting_key, driver_number)`: the driver's
team that weekend. `fct_laps` moved from `20_` to `40_` so it builds after the
dimensions. Checks in `sql/checks/fct_*`: unique, non-null keys and no orphans.

| Table | Grain / key | Source (rows) | Notes |
|---|---|---|---|
| `fct_laps` | driver × lap × session; `(session_key, driver_number, lap_number)` | `stg_laps` (65,106) | Adds `driver_key`, `team_key`; all flags as in Step 2. |
| `fct_stints` | driver × stint × session; `(session_key, driver_number, stint_number)` | `stints_clean` (6,976) | `laps_in_stint`, `tyre_age_at_end` (null for the 1 backwards stint), `stint_reliable`, `lap_end_inferred`, `lap_end_raw`. |
| `fct_pit_stops` | pit-lane pass; `(session_key, driver_number, lap_number)` | `pit_clean` (4,375) | `is_red_flag_stop`: the window `date ± lane_duration` overlaps a red-flag period. Kept, not removed. `pit.date` isn't consistent for red-flag stops: normally ~20 s after the in-lap ends, but the pit exit at Monza and Zandvoort 2026 and the entry at Monte Carlo 2026, so `date` alone misses all of Monza. 368 flagged: races 92 (Monza 21, Zandvoort 21, Monte Carlo 25, Mexico City 25, incl. cars in the pit lane at the red flag or sent out at the restart, lane 55-65 s), qualifying 276 (garage visits overlapping a red flag). Barcelona 2026's 778 s repair stop isn't flagged. `is_pit_lane_start`: the 9 race rows with no lane time. |
| `fct_positions` | driver × position update; `(session_key, date, driver_number)` | `position_clean` (78,334) | — |
| `fct_weather` | reading; `(session_key, date)` | `stg_weather` (11,133) | Session-level: no driver or team keys. Values outside plausible ranges are set to NULL (see "Weather value ranges" below). |
| `fct_starting_grid` | driver × race grid; `(race_session_key, driver_number)` | `stg_starting_grid` (942) | Grid is filed under the Qualifying session; `race_session_key` is the 'Race' in the same meeting (all 45 grids → 45 distinct races). Sprint grids would pair 'Sprint Qualifying' → 'Sprint' the same way. |

**Reconciliation:** each fact has exactly its source's rows, and its source
columns are identical (EXCEPT ALL both ways = 0 rows for all six). No driver-
level fact row is missing `driver_key` or `team_key`.

## Step 3: complete results (`sql/models/46_fct_results.sql`)

`fct_results`: one row per entered driver per session (Race and Qualifying),
key `(session_key, driver_key)`. Built from `dim_entry` × the weekend's two
sessions, left-joined to `stg_session_result`, so a driver without a result row
still has one: 942 entries × 2 = 1,884 rows; 1,877 have a result row.

| `result_status` | Rule (first match wins) | Rows |
|---|---|---|
| Missing from results | no session_result row | 7: Stroll Barcelona 2025 Race; Qualifying: Bortoleto São Paulo 2025, Verstappen / Stroll / Sainz Melbourne 2026, Stroll / Bearman Madrid 2026 (no flying lap, 0-2 laps, but on the grid) |
| the text code (`RT`) | `position_status` set | 1 (Hadjar, Marina Bay 2026 Q) |
| DSQ | `dsq` | 6 (races) |
| DNS | `dns` | 13 race, 1 qualifying |
| Race: DNF | `dnf`, no position | 118 |
| Race: DNF, classified | `dnf` with a position (covered enough distance) | 15 |
| Race: Lapped +N | position and `laps_behind` | 216 (+1: 170, +2: 38, +3: 6, +4: 2) |
| Race: Finished | position, lead lap | 571 |
| Race: Not classified | no position, `laps_behind` | 2 (Stroll +15 Melbourne 2026, Albon +11 Barcelona 2026) |
| Qualifying: DNF, classified | position and `dnf` (time set before stopping) | 11 |
| Qualifying: Classified | position | 914 |
| Qualifying: DNF | `dnf`, no position | 3 |
| Qualifying: Excluded | no position, a Q time, no flags | 5 (Albon, Sainz Marina Bay 2025; Hadjar Miami 2026; Lawson Mexico City 2026; Bearman Las Vegas 2026) |
| Qualifying: No time | no position, no time, no flags | 1 (Ocon, Baku 2025) |

**Validation:** race winners match the official reference for 45 of 45 races
(local date, name, team, laps; check `fct_results_winners_official`). Race
points follow 25-18-15-12-10-8-6-4-2-1 for P1-P10 and 0 otherwise in every
race (101 per race; no fastest-lap point, abolished for 2025; check
`fct_results_points_system`). Every entered driver has exactly one row per
session (check `fct_results_one_row_per_entry`). `grid_position` /
`positions_gained` come from `fct_starting_grid` and are present for every race
row. `build.py` now runs from the repo root, so checks can read
`docs/reference/` files.

## App export from the models

`pipeline/export.py` reads the cleaned models (see `docs/data_model.md`,
"What the app reads"), so rows the cleaning removed never reach the app. To
keep the JSON exactly OpenF1-shaped, staging carries two traceability columns:
`source_row` (a row's position in its source file, so rows keep the API's
order) and `stints.compound_raw` (the compound as sent, incl. 'UNKNOWN'). The
export writes OpenF1's stint values (`lap_end_raw`, `compound_raw`); the
inferred DNF lap and 'UNKNOWN' → NULL stay analysis-only.

Re-exporting all 90 sessions from the models (29 November 2026): 84 files
byte-identical, `index.json` identical, 6 changed. The only changes are the
26 removed stints: Spielberg 2025 Qualifying 12 (cars not in the session),
Melbourne 2025 Race 4, Monaco 2025 Race 4, Monte Carlo 2026 Race 3, Kuala
Lumpur 2026 Race 2, Montréal 2026 Race 1 (zero-length). The P23 positions and
the #236 pit row aren't in any session file (pit isn't exported, and the
fallback position list is only written for sessions without results).

## Step 4: quality checks (`sql/checks/`, `docs/quality_report.md`)

Every check is a SELECT returning the rows that break its rule (0 rows =
pass), headed by `-- severity: FAIL|WARN` and `-- description: …`. FAIL stops
the build (exit 1); WARN only reports. `build.py` prints a summary table and
writes `docs/quality_report.md` (check, severity, description, rows returned,
excepted, status). A file without a valid header counts as a FAIL.

**Exceptions** are listed in `docs/reference/check_exceptions.csv` (check,
session_key, optional driver_number, reason). The check's SQL stays strict and
still returns the row; `build.py` reports it as "excepted" with the reason. An
exception that no longer matches any row (stale) or names an unknown check is
a WARN, so the list can't silently hide new problems. Current list:

| Check | Row | Reason |
|---|---|---|
| `sessions_without_laps` | 9900 Baku 2025 Qualifying | OpenF1 has no laps data (404 after a retry); every other endpoint is present |
| `drivers_per_session_match_entry` | 9971 Barcelona 2025 Race, #18 | Stroll withdrew after qualifying: in the entry list, not in the race files |

48 checks (34 from Step 3 plus 14 added), all FAIL except one WARN. Added in
Step 4, with the evidence behind each (29 November 2026):

| Check | Severity | Rule | Evidence |
|---|---|---|---|
| `neutral_periods_unique_key`, `lap_deletions_unique_key`, `stints_clean_unique_key`, `pit_clean_unique_key`, `position_clean_unique_key` | FAIL | Natural key unique and never null | Every model now has a key check (0 duplicates, 0 nulls in all five) |
| `stg_unique_keys` | FAIL | Every staging table with a natural key: unique, no null key part | 12 tables; `stg_race_control` has no natural key |
| `fct_driver_orphans` | FAIL | Every driver_number in the facts and cleaned tables is in that session's `stg_drivers`; `fct_results` and the grid against `dim_entry` | 0 rows. `fct_results` keeps every entrant by design (Stroll's 'Missing from results' row), so it's compared with the entry list |
| `fct_laps_impossible_times` | FAIL | Lap or sector ≤ 0; lap < 55 s; lap > 3,600 s; race lap > 600 s not neutralized; qualifying lap ≥ 2.15 × fastest without `is_garage_time` | Fastest lap 63.971 s (Spielberg 2025 Q), shortest sector 15.9 s; garage-time laps up to 1,964.7 s; all 79 race laps over 600 s are neutralized (76 red flag up to 2,434.2 s) |
| `stints_clean_no_overlaps` | FAIL | No overlapping or backwards stints among reliable stints, using the final (DNF-extended) `lap_end` | One overlap (Melbourne 2025 #30, stints 2 and 4), already `stint_reliable = false` |
| `drivers_per_session_match_entry` | FAIL | Each Race and Qualifying driver list equals the weekend's `dim_entry`, both ways | 89 of 90 lists match; Barcelona 2025 Race is the exception above |
| `sessions_without_laps` | FAIL | Every ingested session (one with a driver list) has `fct_laps` rows | 89 of 90; Baku 2025 Qualifying is the exception above. Not-yet-ingested (Lusail 2026) and cancelled sessions have no driver list, so they aren't counted |
| `fct_laps_clean_lap_share` | WARN | Share of clean laps per session: Race 0.50-0.97, Qualifying 0.20-0.50 | Race 0.583-0.934 (lowest: wet/neutralized Silverstone 2025, Melbourne 2025, Kuala Lumpur 2026); Qualifying 0.249-0.461 (Las Vegas 2025 highest) |
| `value_ranges_positions` | FAIL | Live positions, result positions and grid slots in 1..the weekend's field size (`dim_entry` count) | 0 rows. The entry list, not the session's list, is the field: Barcelona 2025's race list has 19 drivers but the grid runs to P20 |
| `value_ranges_compounds` | FAIL | Compounds in SOFT, MEDIUM, HARD, INTERMEDIATE, WET or null; `compound_raw` may also be 'UNKNOWN' | 0 rows (2 'UNKNOWN', 8 null stints; 36 laps without a compound) |

**Deliberate-break test** (29 November 2026, with `--checks-only`, then
restored by `build.py --no-load`):

- WARN: every lap of Marina Bay 2026 Qualifying (11384) set clean (share 0.314
  → 1.0). `fct_laps_clean_lap_share` returned that session; status WARN, build
  exit 0.
- FAIL: Madrid 2026 Race (11369) #1 lap 10 set to 0 s (was 99.091 s).
  `fct_laps_impossible_times` returned it as 'not positive'; status FAIL,
  build exit 1.
- Exceptions: with the Baku line removed, `sessions_without_laps` failed; a
  made-up exception was reported as stale.
- After the rebuild, all 48 checks pass and both values are back.

No model changed in Step 4, so row counts are as in Step 3 (`fct_laps`
65,106, `stints_clean` 6,976, `fct_results` 1,884 …).

**Raw validator** (`pipeline/validate_raw.py`): the driver-count check no
longer uses hard-coded season counts (20 / 22). Each session's drivers file
is compared with its weekend's qualifying entry list (the Qualifying
session's drivers file, read even when only races are selected), naming any
driver missing on either side. The position range check uses the same entry
list as the field size. On 2025-2026 Race and Qualifying the report's
summary counts are unchanged; the one driver-count WARN now reads "19
drivers, 20 in the weekend's qualifying entry list; in the entry list but not
this session: STR #18" (Barcelona 2025).

## Step 5: analysis marts (`sql/marts/`), PROTOTYPE

> **PROTOTYPE — built as a pipeline test, not the final analysis.** These marts
> exercise the pipeline end to end (models → marts → checks) and keep building,
> with their checks, for that purpose. The real analysis SQL will be written
> separately once building and testing are complete; nothing here is exported
> to the app. Their numbers and sanity checks are not findings.

`build.py` runs `sql/marts/` after the models and before the checks. Each file
starts with the question, grain, method (with evidence) and caveats. Marts
don't change or remove model rows; they read the models.

### `mart_tyre_degradation` (+ `mart_fuel_effect`)

Race laps with `is_clean_lap`, `stint_reliable` and a known compound; one row
per (year, circuit_key, compound), 121 rows.

- `slope_s_per_lap` / `r2`: `regr_slope(lap_duration, tyre_age_on_lap)` pooled.
- **Fuel correction.** Inside a stint tyre age and fuel burn both rise by one
  per lap, so the raw slope is wear minus fuel gain (raw medians are about 0).
  They separate only where tyre age resets at a stop while the race lap keeps
  counting, so per season the time is regressed on tyre age and lap number
  together, within (session, driver, compound) groups (two-variable least
  squares, closed form). Fuel (race-progress) effect: **-0.060 s/lap (2025),
  -0.044 s/lap (2026)**; per race, where identifiable, -0.03 to -0.08 (one-stop
  races can't be estimated, hence one pooled value per season). Corrected lap =
  `lap_duration - fuel * (lap_number - 1)`; `slope_fuel_corrected` is the slope
  of that. `within_stint_slope_fuel_corrected` (per-stint de-meaned) is the
  robustness check.
- **Minimum sample: 100 laps from 10 stints** (slopes null below; 96 of 121
  groups qualify). The slope's standard error falls from 0.198 s/lap (< 20
  laps) to 0.019 (100-199) and 0.006 (200+), against degradation of 0.03-0.08.

### `mart_teammate_gaps` (+ `mart_teammate_gaps_by_session`)

Teammates from `dim_entry`; best flying lap (`is_clean_lap`) per Q part,
checked against the official Q1/Q2/Q3 times (agree in 2,009 of 2,010); where
they disagree or there's no lap the official time is used (Baku 2025: all
official, no laps data; Bearman Imola 2025: lap not counted after review;
Bortoleto São Paulo 2026: wet lap not flagged flying), and a lap with no
official time isn't used (Hülkenberg Sakhir 2025 Q2). Drivers with a null
qualifying position (Excluded, DNS, no time …) and their teammate are left
out for that session. Highest part both reached; `gap_pct = (driver -
teammate) / teammate * 100`. Summary per pair per season: median, sessions
compared, `meets_min_sample` (>= 5 sessions; session-to-session SD 0.51 pp).
910 session rows (455 comparisons in 45 sessions), 28 pairs.

### `mart_era_comparison` (+ `mart_era_circuit_season`)

Per circuit and season, then every pair of seasons (year_a < year_b) on
circuits matched by `circuit_key`; no year is hard-coded. Pole time (official
Q time of P1), median clean race lap of the top 10, pit stops per driver,
on-track overtakes.

- **Overtakes removed** (first reason wins): not during racing laps, inside an
  SC/VSC/red-flag period, either driver on a pit in- or out-lap. All races:
  2025 5,855 overtakes, removed 61 / 348 / 2,927 (not racing / neutralized /
  pit lap); 2026 5,440, removed 109 / 398 / 2,060. On the 19 shared circuits:
  2025 4,170 → 1,636 on track, 2026 4,812 → 2,648.
- **Pit stops** exclude red-flag stops, pit-lane starts, and passes made while
  the Safety Car led the field through the pit lane without a compound change
  (Melbourne 2025 32, Montréal 2025 36, Baku 2026 15, Monte Carlo 2026 5).
  Without this, Melbourne 2025 had 4.3 and Montréal 2025 4.1 stops per driver.
- **Layout flag.** `lap_count_differs` uses the official lap counts; 3 of 19
  differ (Melbourne 57/58, Montréal 70/68, Spielberg 70/71). All three are
  explained by race control: aborted starts (Melbourne 2025, Spielberg 2025)
  and two extra formation laps (Montréal 2026). `layout_change_suspected`
  (differs and no such message) is false everywhere; none of the three stands
  out in `lap_time_change_vs_typical` either.

### Sanity checks against what's known about F1 (6 December 2026)

- **Softs degrade fastest: yes in 2025, not in 2026.** 2025 medians (fuel
  corrected): soft 0.078, hard 0.055, medium 0.045 s/lap (within-stint: soft
  0.083 > medium 0.057 > hard 0.039). 2026: medium 0.040, hard 0.037, soft
  0.021 (within-stint 0.033 / 0.037 / 0.047 for soft / medium / hard). In the 7
  races of 2026 where soft and hard both qualify, soft is lower in 6. This is
  selection: 2026 softs were raced far more (351 stints vs 193) and long (mean
  age 13.7 laps, up to 37), i.e. teams ran them where they lasted. The slopes
  describe tyres as used, not a controlled test.
- **Fuel effect is plausible:** -0.060 s/lap (2025) is the rule-of-thumb value
  (~0.03 s/kg × ~1.8 kg/lap); 2026 is smaller (-0.044), as 2026 cars carry less
  fuel. Raw slopes near 0 show why the correction is needed.
- **Negative slopes** (Silverstone 2025, Spa 2025, Kuala Lumpur 2026 …) are
  wet or drying races, where the track gets faster during a stint; and
  intermediates in general.
- **Most teammate gaps are under 1%: yes.** All 22 pairs with >= 5 sessions;
  median absolute pair gap 0.245% (2025) and 0.241% (2026). Over 1% only for
  short spells: Lawson next to Verstappen (2 sessions, +1.12%), the Haas
  stand-ins Câmara (+2.61%, 1 session) and Hirakawa (+1.11%, 1).
  Verstappen-Tsunoda -0.72% (Verstappen faster in all 21) is the biggest
  regular gap, which matches the 2025 season.
- **2026 cars are slower: yes.** On the 19 shared circuits the median pole is
  2.5% slower and the median top-10 race lap 2.2% slower. Exceptions are
  weather: Las Vegas 2025 qualifying was wet (2026 pole 13% faster), São Paulo
  2026 qualifying wet (+25.8%); Melbourne and Silverstone 2025 races were wet
  (2026 race pace 7.8% and 7.5% faster).
- **Overtaking up in 2026:** on-track overtakes +62% on the shared circuits
  (1,636 → 2,648), raw swaps +15%; fewer swaps fall on pit laps. Not a
  back-and-forth artifact: 16-17% of passes are undone within 60 s in both
  seasons. The 2026 rules were meant to make overtaking easier.
- Pit stops per driver: median 1.35 (2025) and 1.45 (2026); Monza 2026 0.41
  (a red flag gave free tyre changes, not counted as stops).

### Checks added (all FAIL)

`mart_unique_keys` (every mart table), `mart_tyre_degradation_sample` (slopes
exactly where the sample is met; fuel effect on >= 5,000 laps and >= 5 races),
`mart_teammate_gaps_sample` (counts, mirror rows, no null-position driver),
`mart_era_comparison_sample` (pole, lap count, >= 100 clean top-10 laps,
>= 15 starters, overtake counts add up). 52 checks pass (54 since the weather and reference checks were added).

## Weather value ranges (`sql/models/44_fct_weather.sql`, 6 December 2026)

Every reading is kept (11,133 → 11,133, key unique); a value outside its
plausible range is set to NULL, `out_of_range_fields` lists which, and
`track_temperature_raw` keeps the value as sent.

| Field | Range | Seen in the data |
|---|---|---|
| `air_temperature` | 0-50 °C | 11.6-35.1 |
| `track_temperature` | 5-75 °C | 12.0-59.0, plus 14 readings of exactly 0.0 |
| `humidity` | 0-100 % | 12.0-94.3 |
| `pressure` | 700-1100 hPa | 780.3 (Mexico City, altitude) - 1028.9 |
| `wind_speed` | 0-30 m/s | 0.0-6.9 |
| `wind_direction` | 0-360° | 0-360 |

**Nulled: 14 track temperatures, all exactly 0.0 °C, all 2026** (Qualifying
4, Race 10; 2025: 0). Each is a single reading between neighbours of 14-59 °C
with air at 12-33 °C; otherwise track temperature is never below 12.0 °C and
always at least 0.2 °C above air. Sessions: Baku, Kuala Lumpur and Mexico City
races (2 each), Marina Bay Q and race, Las Vegas Q and race, São Paulo Q and
race, Austin race, Kuala Lumpur Q (1 each). Reference sessions: 11384 Marina
Bay Q 1 (its 0 °C track low is gone: now 38.2 °C); 11369, 9939, 11361, 9693: 0.
Other jumps between neighbouring readings (São Paulo 2026, 20-40 °C as cloud
comes and goes) are plausible and kept. Check: `fct_weather_value_ranges`.

Re-export: exactly these 11 session files changed, each only in the nulled
`track_temperature` values (0.0 → null); `index.json` unchanged. The app's
`getMinBy` / `getMaxBy` / `getAverageBy` (`src/utilities.js`) now skip nulls,
which they previously treated as 0.

## Partial data (the scheduled job's fresh machine, 6 December 2026)

A fresh checkout holds only the newly ingested sessions. Three changes make the
build correct on such a database; on the full data none changes a row
(dim_entry 942, fct_results 1,884, fct_laps 65,106; export byte-identical):

- `load.py` creates an empty `raw_<endpoint>` (columns from ingest.py's
  schema) when an endpoint has no files; e.g. a race alone has no
  `starting_grid` (it's filed under the qualifying session).
- `dim_entry` falls back to the Race's driver list when the weekend's
  Qualifying list isn't in the database. Evidence: all 941 race-list drivers
  are in their Qualifying list with the same name and team; only Stroll
  (Barcelona 2025, withdrew) is in a Qualifying list but not the race's.
- `fct_results` only creates rows for the Race / Qualifying sessions present
  (with a driver list), not for every session in the schedule.

**Check scope.** `build.py` judges only the sessions present by default;
`--full-scope` (the full local build) adds the completeness checks: every race
in the official reference present, no finished Race / Qualifying session
without laps up to the latest session with data, and the mart sample sizes.
Races present but not in the reference are a WARN
(`fct_results_races_in_reference`), since a new race is ingested before the
reference is updated. An exception for a session that isn't present is only
stale under `--full-scope`.

**Test** (fresh clone of `data-pipeline`, no `data/`, schedule plus only the
Madrid 2026 race's raw files): build passes, 54 of 54 checks; dim_entry 22 from
the race list, fct_results 22; `export.py` leaves all 91 files in
`public/data` byte-identical. With `--full-scope` the same database fails as it
should: 44 reference races and 27 finished sessions missing, mart samples too
small, both exceptions stale.

## Known limitations

- Qualifying in-laps can't be identified (`is_pit_in_lap` is null), so
  `is_pit_lap` is only known to be true for qualifying out-laps. The flying-lap
  rule makes this irrelevant for clean qualifying laps.
- Deletions with no lap number and no time (23 qualifying messages) aren't
  matched; 2 qualifying laps were invalidated without any deletion message.
- `stint_reliable = false` marks garbled drivers but doesn't fix them; their
  stint columns still come from the exactly-one-match rule.
- Sessions without lap data (Baku 2025 Qualifying) have no `fct_laps` rows.

## Planned (Step 3 and later)

- Pace analysis excludes qualifying times where `position` is null
  (`data_quirks.md`, "session_result odd rows").
- The complete results table gets one `result_status` column (`Finished`,
  `Lapped`, `Not classified`, `DNF`, `DNS`, `DSQ`, or the text code).
- Qualifying in-laps (e.g. the lap before each out-lap): not yet verified.
