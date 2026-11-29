-- fct_laps: every lap, with its session, driver and tyre context
--
-- Grain:       one row per driver per lap per session
-- Natural key: (session_key, driver_number, lap_number)
-- Built from:  stg_laps (one row per lap; every lap appears exactly once)
--
-- Join rules (none of them can add or drop a lap):
--   stg_sessions  LEFT JOIN on session_key. session_key is unique in
--                 stg_sessions, so each lap matches at most one session.
--   stg_drivers   LEFT JOIN on session_key AND driver_number. Driver numbers
--                 are only unique within a session, and (session_key,
--                 driver_number) is unique in stg_drivers, so each lap matches
--                 at most one driver. A lap with no driver row keeps nulls.
--   dim_entry     LEFT JOIN on (meeting_key, driver_number), unique in
--                 dim_entry: adds driver_key (stable across seasons) and
--                 team_key (the driver's team that weekend). Every lap matches
--                 an entry. (fct_laps builds after the dimensions, hence 40_.)
--   stints_clean  (sql/models/12_stints_clean.sql: stray and zero-length
--                 stints removed, DNF last stints extended by one lap.)
--                 A lap can fall inside zero, one or several stints when the
--                 stint data is garbled (overlapping or backwards lap ranges).
--                 Joining stints directly would repeat such laps, so matches
--                 are first collapsed to one row per lap (stint_matches), and
--                 that is LEFT JOINed on the lap's natural key: at most one row.
--                 A stint matches when lap_start <= lap_number <= lap_end for
--                 the same session and driver. stint_match_count says how many
--                 matched; the stint columns are filled only when exactly one
--                 did, and left null otherwise (no guessing between stints).
--   pit_clean     (stg_pit without rows for cars not in the session.)
--                 Reduced to one row per (session_key, driver_number,
--                 lap_number) with DISTINCT (pit_in_laps), then LEFT JOINed on
--                 the lap's natural key: at most one row per lap.
--   stg_session_result  LEFT JOIN on (session_key, driver_number), unique in
--                 stg_session_result: at most one result per lap.
--   chequered     One row per session (the last CHEQUERED flag in
--                 stg_race_control, GROUP BY session_key), LEFT JOINed on
--                 session_key: at most one row per lap.
--
-- Columns added here:
--   lap_end_time     date_start + lap_duration seconds (a timestamp; null when
--                    either is null). Named _time so it isn't confused with a
--                    stint's lap_end (a lap number).
--   tyre_age_on_lap  tyre_age_at_start + (lap_number - lap_start): laps on the
--                    tyres at this lap, counting this one's position in the stint.
--   is_pit_in_lap    The lap ended in the pit lane (races only; see below).
--   is_pit_lap       is_pit_in_lap OR is_pit_out_lap. SQL's three-valued OR:
--                    true for any out-lap, unknown (null) where is_pit_in_lap
--                    is unknown and the lap isn't an out-lap.
--   is_pit_out_lap is kept exactly as OpenF1 sends it.
--
-- Pit convention, checked against every stg_pit row (27 November 2026):
--   Races: pit.lap_number is the IN-lap. The driver's next lap
--     (lap_number + 1) is an OpenF1 pit-out lap for 817 of 821 pit rows in
--     2025 (99.5%) and 845 of 863 in 2026 (97.9%). The 22 exceptions all have
--     known causes: missing lap data (Miami 2025, 4), stops under a Safety Car
--     (Melbourne 2026 lap 46, 5), pit rows numbered with the wrong lap
--     (Melbourne 2026 "lap 18" rows timed when the race was on lap 26, 3),
--     a pit row after the driver's last lap (1), and pit-lane starts (Mexico
--     City 2026 lap 1, 9).
--     The pit-lane starts are the only race pit rows with no lane_duration,
--     and their lap 1 is already a pit-out lap, so they aren't stops: rows
--     with a null lane_duration are not used as in-laps.
--   Qualifying: the in-lap reading does NOT hold (next lap is an out-lap for
--     only 2.5% / 11.2% of rows). There, pit.lap_number is the OUT-lap itself
--     (94.8% in 2025, 81.2% in 2026): a qualifying pit row records a garage
--     visit, numbered by the lap the car goes out on. So is_pit_in_lap is null
--     (unknown) for qualifying, and for any session with no pit data at all.
--
-- is_lap1: true only for lap 1 of a Race session (sprints included), the
-- standing start, which runs slower than racing laps (median 100.7 s against
-- 98.1 s on lap 2). False in qualifying: there, all 918 lap 1s are garage
-- out-laps (is_pit_out_lap) and 808 of them have no lap time, so a lap-1 flag
-- would only repeat is_pit_out_lap. Lap 1 never counts as "after finish".
--
-- is_after_finish: the lap started after the driver's race or session was
-- over (cool-down / in-laps after the flag). Evidence (27 November 2026):
--   Signal A, lap_number > number_of_laps (from stg_session_result), is wrong
--     on its own: it marks 132 DNF retirement laps and 11 DNS laps (laps that
--     were never completed, not laps after the finish), and in qualifying
--     number_of_laps counts in- and out-laps (so it misses all 240 laps after
--     the final flag) and is 0 for drivers whose times were deleted (69 laps).
--   Signal B, date_start >= the last CHEQUERED flag, is right but race-control
--     times are truncated to whole seconds, so it can miss a cool-down lap that
--     starts within a second of the flag (Spa-Francorchamps 2026 Race #12 lap
--     45 started at 14:28:35.029, flag logged at 14:28:36).
--   Rule:
--     Race:       B, OR (A for drivers still running at the end, i.e. not
--                 dnf, dns or dsq). Catches Norris Melbourne 2025 lap 58
--                 (both signals) and the Spa case (A only).
--     Qualifying: B only, with the session's last chequered flag (end of Q3).
--   Laps with no date_start (some lap 1s) or sessions with no chequered flag
--   fall back to what's known: false unless A applies.
--
-- Neutralization flags (sql/models/10_neutral_periods.sql has the periods):
--   Lap times for overlap checks: the lap's own date_start and lap_end_time.
--   For a lap with no date_start (24 race and 46 qualifying lap 1s), the end
--   is the driver's next lap's start, and the start is that minus
--   lap_duration (when known). A lap with neither can only match by lap number.
--   is_sc_lap / is_vsc_lap / is_red_flag_lap: the lap overlaps a period of
--     that type in time (lap start < period end, lap end > period start), OR
--     (races) its lap_number is within the period's start_lap..end_lap. The
--     joins are EXISTS checks, so they can't add rows. Whole-second
--     race-control times: SC and VSC periods get 1 s added to their end. Red
--     flags end at the resumption, and laps starting at that second are the
--     restart, not the stoppage, so they get no extra second.
--   is_field_slow (races only; false in qualifying): most of the field is far
--     slower than the session's typical pace on this lap number, and so is
--     this lap. Evidence (27 November 2026, field median of non-pit laps per
--     race lap number, as a ratio to the session's typical pace = median of
--     non-pit laps after lap 1, outside logged periods and after-finish laps):
--       lap numbers outside logged periods: median 1.000, 95th pct 1.026
--       lap numbers in logged SC periods: 5th pct about 1.19, median 1.45
--       normal lap 1s (standing start): 1.07-1.28; next value 1.78
--     Thresholds: field median >= 1.25 x typical (lap 1: >= 1.40), with at
--     least 5 laps timed on that lap number, AND this lap's own time over the
--     same threshold (or missing). The second condition matters late in races:
--     a VSC on the leader's lap 63 slows lapped cars' lap 62, so lap 62's
--     field median is slow while the leaders' lap 62 was a racing lap
--     (Barcelona 2026 lap 62, Zandvoort 2026 lap 54).
--     It catches unlogged neutralizations: starts behind the Safety Car (Spa
--     2025 laps 1-4, Kuala Lumpur 2026 laps 1-2) and the restart laps after
--     red flags (Monza 2026 laps 5-6, Zandvoort 2026 lap 4, Mexico City 2026
--     lap 47, Monte Carlo 2026 lap 70). Wet-weather laps (1.12-1.21) stay below
--     the threshold.
--   is_neutralized = is_sc_lap OR is_vsc_lap OR is_red_flag_lap OR is_field_slow.
--
-- is_deleted: race control deleted the lap's time (track limits or double
-- yellow) and didn't reinstate it: the lap's latest matched action in
-- lap_deletions (sql/models/15_lap_deletions.sql) is a deletion. Grouped to
-- one row per lap before the join, so no lap can repeat. Deletions that
-- couldn't be matched to a lap (35 of 1,145, mostly qualifying messages with
-- no lap number or time, and Baku 2025 Qualifying, which has no lap data)
-- aren't flagged.
--
-- is_garage_time (qualifying only): the lap includes time in the garage
-- between runs. Rule: lap_duration >= 2.15 x the session's fastest lap.
-- Evidence (27 November 2026, qualifying laps as a ratio to the session's
-- fastest): flying laps 1.00-1.10, out/in/cool-down laps tail off from 1.3;
-- laps with garage time form a second group from about 2.3 up to ~1,500 s.
-- The fewest laps in between are at 2.15-2.20 (9 and 11 laps per 0.05 bin, vs
-- 18-52 on either side), so the cut is 2.15. For a typical fastest lap of
-- 83.5 s that is ~180 s: a minute more than even a slow out-lap, while a
-- pit-lane pass alone costs ~18 s. Many such laps aren't is_pit_out_lap
-- (Melbourne 2025: 74 laps; also Montréal 2025/2026, Melbourne 2026, Monaco
-- 2025, Monte Carlo 2026), so this doesn't rely on the pit flags.
--
-- is_outlier (races only): a lap much slower than the same driver's typical
-- pace in the same stint (mistakes, traffic, damage). Only laps not already
-- excluded by another flag are considered (timed, not pit, not lap 1, not
-- after the finish, not neutralized, not deleted); the stint's typical pace
-- is the median of those laps. Rule: lap_duration >= 1.12 x that median.
-- Evidence (42,379 such race laps): median ratio 1.000, 99th pct 1.043; the
-- count per 0.01 bin falls smoothly 403 (1.03), 190, 94, 55, 41, 28, 15, 12,
-- 5 (1.11) to 3 (1.12), then a flat sparse tail (11, 3, 6, 8, 2, ... up to
-- 1.85). The cut sits at that minimum: 1.12 x, about +11 s on a 90 s lap.
-- The tail is yellow-flag incidents, blue-flag traffic and wet early-stint
-- laps (e.g. Kuala Lumpur 2026 laps 3-7).
--
-- stint_reliable: false for every lap of a driver whose stints are still
-- garbled (stints_clean.stint_reliable; Melbourne 2025 and Kuala Lumpur 2026
-- wet starts). The stint columns are still filled by the exactly-one-match
-- rule, but analyses using compound or tyre age should filter on it. Null for
-- a driver with no stints at all (Piastri, Melbourne 2026, DNS).
--
-- is_flying_lap (qualifying only; false in races): a push lap. Each lap is
-- assigned to its qualifying part (Q1/Q2/Q3) by the qualifying_phase of the
-- latest race-control message at or before the lap's end (laps before the
-- first such message are Q1). Rule: timed, not a pit or garage-time lap, and
-- lap_duration < 1.07 x the fastest non-deleted lap of the same part.
-- Evidence (27 November 2026): relative to the part's fastest lap, the
-- count of non-pit, non-garage laps per 0.01 bin falls 512 (1.02), 216, 108,
-- 76, 43 to 38 at 1.07, stays flat to 1.10 (57, 43, 42), then the slow laps
-- (in-laps, cool-down laps) build up from 1.11. The part, not the whole
-- session, is the reference because the track changes between parts: against
-- the session's fastest lap, official Q times reach 1.171 (São Paulo 2026,
-- wet); against their part's fastest, 2,012 of the 2,022 official times that
-- appear as laps are within 1.06. The two official times above 1.07 aren't
-- flagged: Bearman, Las Vegas 2026 Q1 (1.141; the result gives him no
-- position) and Bortoleto, São Paulo 2026 Q1 (1.117, wet).
--
-- is_clean_lap: a representative racing lap. True only if ALL of:
--   lap_duration is not null            (it has a time)
--   NOT is_pit_lap                      (not a pit in- or out-lap; unknown
--                                        in-laps in qualifying count as not pit)
--   NOT is_lap1                         (not the race's standing-start lap)
--   NOT is_after_finish                 (not a cool-down lap)
--   NOT is_neutralized                  (no SC, VSC, red flag or slow field)
--   NOT is_deleted                      (time not deleted by race control)
--   NOT is_garage_time                  (qualifying: no garage time inside)
--   NOT is_outlier                      (races: not an abnormally slow lap)
--   is_flying_lap, in qualifying        (qualifying: a push lap, not an in-lap
--                                        or cool-down lap)
-- A known compound is NOT required; analyses that need one filter on
-- compound separately.
-- The segments_sector_* lists stay in stg_laps.

CREATE OR REPLACE TABLE fct_laps AS
WITH stint_matches AS (
    -- One row per lap that falls inside at least one stint
    SELECT
        l.session_key,
        l.driver_number,
        l.lap_number,
        count(*) AS stint_match_count,
        -- With exactly one match, min() is just that stint's value
        CASE WHEN count(*) = 1 THEN min(st.stint_number) END                 AS stint_number,
        CASE WHEN count(*) = 1 THEN min(st.compound) END                     AS compound,
        CASE WHEN count(*) = 1
             THEN min(st.tyre_age_at_start + l.lap_number - st.lap_start) END AS tyre_age_on_lap
    FROM stg_laps AS l
    JOIN stints_clean AS st
      ON  st.session_key   = l.session_key
      AND st.driver_number = l.driver_number
      AND l.lap_number BETWEEN st.lap_start AND st.lap_end
    GROUP BY l.session_key, l.driver_number, l.lap_number
),
driver_stints AS (
    -- One row per driver per session: are all their stints reliable?
    SELECT session_key, driver_number, bool_and(stint_reliable) AS stint_reliable
    FROM stints_clean
    GROUP BY session_key, driver_number
),
pit_sessions AS (
    -- Race sessions that have pit data, so a missing pit row means "no stop"
    SELECT DISTINCT p.session_key
    FROM pit_clean AS p
    JOIN stg_sessions AS s USING (session_key)
    WHERE s.session_type = 'Race'
),
pit_in_laps AS (
    -- Race in-laps: one row per lap that ended in the pit lane. Pit-lane
    -- starts (no lane_duration) aren't stops and are left out.
    SELECT DISTINCT p.session_key, p.driver_number, p.lap_number
    FROM pit_clean AS p
    JOIN pit_sessions USING (session_key)
    WHERE p.lane_duration IS NOT NULL
),
chequered AS (
    -- When the session ended: the last chequered flag (qualifying shows one per
    -- part; the last is the end of Q3). One row per session.
    SELECT session_key, max(date) AS chequered_at
    FROM stg_race_control
    WHERE flag = 'CHEQUERED'
    GROUP BY session_key
),
base AS (
SELECT
    -- Session
    l.session_key,
    s.meeting_key,
    s.year,
    s.session_name,
    s.session_type,

    -- Driver (from the same session's driver list) and keys to the dimensions
    l.driver_number,
    e.driver_key,
    e.team_key,
    d.name_acronym,
    d.team_name,
    d.team_colour,

    -- Lap
    l.lap_number,
    l.date_start,
    l.date_start + to_microseconds(CAST(round(l.lap_duration * 1000000) AS BIGINT)) AS lap_end_time,
    l.lap_duration,
    l.duration_sector_1,
    l.duration_sector_2,
    l.duration_sector_3,
    l.is_pit_out_lap,                                   -- as sent by OpenF1
    CASE WHEN ps.session_key IS NOT NULL
         THEN pi.lap_number IS NOT NULL END AS is_pit_in_lap,   -- null: unknown
    (CASE WHEN ps.session_key IS NOT NULL
          THEN pi.lap_number IS NOT NULL END) OR l.is_pit_out_lap AS is_pit_lap,
    s.session_type = 'Race' AND l.lap_number = 1 AS is_lap1,
    CASE
        WHEN s.session_type = 'Race' THEN
            coalesce(l.date_start >= ch.chequered_at, false)
            OR coalesce(l.lap_number > r.number_of_laps
                        AND NOT (coalesce(r.dnf, false) OR coalesce(r.dns, false) OR coalesce(r.dsq, false)), false)
        WHEN s.session_type = 'Qualifying' THEN
            coalesce(l.date_start >= ch.chequered_at, false)
    END AS is_after_finish,
    l.i1_speed,
    l.i2_speed,
    l.st_speed,
    l.source_row,                                       -- position in the source file (API order)

    -- Tyres (null unless exactly one stint matched)
    m.stint_number,
    m.compound,
    m.tyre_age_on_lap,
    coalesce(m.stint_match_count, 0) AS stint_match_count,
    ds.stint_reliable
FROM stg_laps AS l
LEFT JOIN stg_sessions AS s
  ON s.session_key = l.session_key
LEFT JOIN stg_drivers AS d
  ON  d.session_key   = l.session_key
  AND d.driver_number = l.driver_number
LEFT JOIN stint_matches AS m
  ON  m.session_key   = l.session_key
  AND m.driver_number = l.driver_number
  AND m.lap_number    = l.lap_number
LEFT JOIN pit_sessions AS ps
  ON ps.session_key = l.session_key
LEFT JOIN pit_in_laps AS pi
  ON  pi.session_key   = l.session_key
  AND pi.driver_number = l.driver_number
  AND pi.lap_number    = l.lap_number
LEFT JOIN dim_entry AS e
  ON  e.meeting_key   = s.meeting_key
  AND e.driver_number = l.driver_number
LEFT JOIN driver_stints AS ds
  ON  ds.session_key   = l.session_key
  AND ds.driver_number = l.driver_number
LEFT JOIN stg_session_result AS r
  ON  r.session_key   = l.session_key
  AND r.driver_number = l.driver_number
LEFT JOIN chequered AS ch
  ON ch.session_key = l.session_key
),
lap_times AS (
    -- Start and end of each lap for overlap checks, filling lap 1s that have
    -- no date_start from the driver's next lap
    SELECT
        b.session_key, b.driver_number, b.lap_number,
        coalesce(b.date_start,
                 nxt.next_start - to_microseconds(CAST(round(b.lap_duration * 1000000) AS BIGINT))) AS t_start,
        coalesce(b.lap_end_time, nxt.next_start) AS t_end
    FROM base AS b
    LEFT JOIN (
        SELECT session_key, driver_number, lap_number,
               lead(date_start) OVER (PARTITION BY session_key, driver_number ORDER BY lap_number) AS next_start
        FROM stg_laps
    ) AS nxt USING (session_key, driver_number, lap_number)
),
period_flags AS (
    -- One row per lap: does it overlap (or fall in the lap range of) each period type?
    SELECT
        t.session_key, t.driver_number, t.lap_number,
        bool_or(p.period_type = 'SC')  AS is_sc_lap,
        bool_or(p.period_type = 'VSC') AS is_vsc_lap,
        bool_or(p.period_type = 'RED') AS is_red_flag_lap
    FROM lap_times AS t
    JOIN neutral_periods AS p
      ON p.session_key = t.session_key
     AND (   (t.t_start < p.end_time + CASE WHEN p.period_type = 'RED' THEN INTERVAL 0 SECOND
                                            ELSE INTERVAL 1 SECOND END
              AND t.t_end > p.start_time)
          OR t.lap_number BETWEEN p.start_lap AND p.end_lap)
    GROUP BY t.session_key, t.driver_number, t.lap_number
),
typical_pace AS (
    -- Each race's typical racing lap: median of non-pit laps after lap 1,
    -- not after the finish, and not in a logged period
    SELECT b.session_key, median(b.lap_duration) AS typical
    FROM base AS b
    LEFT JOIN period_flags AS f USING (session_key, driver_number, lap_number)
    WHERE b.session_type = 'Race' AND b.lap_number > 1
      AND NOT coalesce(b.is_pit_lap, false) AND NOT b.is_after_finish
      AND f.session_key IS NULL
    GROUP BY b.session_key
),
field_pace AS (
    -- The field's median non-pit lap time on each race lap number
    SELECT session_key, lap_number, median(lap_duration) AS field_median, count(lap_duration) AS timed
    FROM base
    WHERE session_type = 'Race' AND NOT coalesce(is_pit_lap, false) AND NOT is_after_finish
    GROUP BY session_key, lap_number
),
deleted_laps AS (
    -- One row per lap with a matched deletion or reinstatement; deleted if
    -- the latest of them is a deletion
    SELECT session_key, driver_number, matched_lap AS lap_number,
           arg_max(action, date) = 'deleted' AS is_deleted
    FROM lap_deletions
    WHERE matched_lap IS NOT NULL
    GROUP BY session_key, driver_number, matched_lap
),
field_slow AS (
    -- is_field_slow per lap (thresholds and evidence in the header)
    SELECT
        b.session_key, b.driver_number, b.lap_number,
        coalesce(
            b.session_type = 'Race'
            AND fp.timed >= 5
            AND fp.field_median >= tp.typical * CASE WHEN b.lap_number = 1 THEN 1.40 ELSE 1.25 END
            AND (b.lap_duration IS NULL
                 OR b.lap_duration >= tp.typical * CASE WHEN b.lap_number = 1 THEN 1.40 ELSE 1.25 END),
            false) AS is_field_slow
    FROM base AS b
    LEFT JOIN typical_pace AS tp USING (session_key)
    LEFT JOIN field_pace AS fp USING (session_key, lap_number)
),
flagged AS (
SELECT
    b.*,
    coalesce(f.is_sc_lap, false)       AS is_sc_lap,
    coalesce(f.is_vsc_lap, false)      AS is_vsc_lap,
    coalesce(f.is_red_flag_lap, false) AS is_red_flag_lap,
    fs.is_field_slow,
    coalesce(f.is_sc_lap, false) OR coalesce(f.is_vsc_lap, false)
        OR coalesce(f.is_red_flag_lap, false) OR fs.is_field_slow AS is_neutralized,
    coalesce(dl.is_deleted, false)     AS is_deleted
FROM base AS b
LEFT JOIN period_flags AS f USING (session_key, driver_number, lap_number)
JOIN field_slow AS fs USING (session_key, driver_number, lap_number)
LEFT JOIN deleted_laps AS dl USING (session_key, driver_number, lap_number)
),
quali_best AS (
    -- Each qualifying session's fastest lap
    SELECT session_key, min(lap_duration) AS best
    FROM flagged
    WHERE session_type = 'Qualifying'
    GROUP BY session_key
),
outlier_pool AS (
    -- Race laps not already excluded by another flag: the only laps that can
    -- be outliers, and the laps a stint's typical pace is measured on
    SELECT *
    FROM flagged
    WHERE session_type = 'Race'
      AND lap_duration IS NOT NULL
      AND NOT coalesce(is_pit_lap, false)
      AND NOT is_lap1
      AND NOT is_after_finish
      AND NOT is_neutralized
      AND NOT is_deleted
      AND stint_number IS NOT NULL
),
stint_pace AS (
    -- Typical pace per driver per stint: median of the pool's laps
    SELECT session_key, driver_number, stint_number, median(lap_duration) AS stint_median
    FROM outlier_pool
    GROUP BY session_key, driver_number, stint_number
),
outliers AS (
    SELECT o.session_key, o.driver_number, o.lap_number
    FROM outlier_pool AS o
    JOIN stint_pace AS sp USING (session_key, driver_number, stint_number)
    WHERE o.lap_duration >= 1.12 * sp.stint_median
),
with_garage AS (
    SELECT
        fl.*,
        coalesce(fl.session_type = 'Qualifying'
                 AND fl.lap_duration >= 2.15 * qb.best, false) AS is_garage_time,
        ol.lap_number IS NOT NULL                              AS is_outlier
    FROM flagged AS fl
    LEFT JOIN quali_best AS qb USING (session_key)
    LEFT JOIN outliers AS ol USING (session_key, driver_number, lap_number)
),
lap_part AS (
    -- Qualifying part of each lap: the latest race-control qualifying_phase at
    -- or before the lap's end (Q1 before the first one). One row per lap.
    SELECT t.session_key, t.driver_number, t.lap_number,
           coalesce(rc.qualifying_phase, 1) AS qualifying_part
    FROM lap_times AS t
    ASOF LEFT JOIN (SELECT session_key, date, qualifying_phase
                    FROM stg_race_control WHERE qualifying_phase IS NOT NULL) AS rc
      ON rc.session_key = t.session_key AND t.t_end >= rc.date
),
part_best AS (
    -- Fastest non-deleted lap of each qualifying part
    SELECT g.session_key, lp.qualifying_part, min(g.lap_duration) AS best
    FROM with_garage AS g
    JOIN lap_part AS lp USING (session_key, driver_number, lap_number)
    WHERE g.session_type = 'Qualifying' AND NOT g.is_deleted
    GROUP BY g.session_key, lp.qualifying_part
),
final AS (
    SELECT
        g.*,
        CASE WHEN g.session_type = 'Qualifying' THEN lp.qualifying_part END AS qualifying_part,
        coalesce(g.session_type = 'Qualifying'
                 AND g.lap_duration IS NOT NULL
                 AND NOT coalesce(g.is_pit_lap, false)
                 AND NOT g.is_garage_time
                 AND g.lap_duration < 1.07 * pb.best, false) AS is_flying_lap
    FROM with_garage AS g
    LEFT JOIN lap_part AS lp USING (session_key, driver_number, lap_number)
    LEFT JOIN part_best AS pb ON pb.session_key = g.session_key AND pb.qualifying_part = lp.qualifying_part
)
SELECT
    *,
    -- Each condition is explained in the header (is_clean_lap)
    lap_duration IS NOT NULL
    AND NOT coalesce(is_pit_lap, false)
    AND NOT is_lap1
    AND NOT is_after_finish
    AND NOT is_neutralized
    AND NOT is_deleted
    AND NOT is_garage_time
    AND NOT is_outlier
    AND (session_type <> 'Qualifying' OR is_flying_lap) AS is_clean_lap
FROM final;
