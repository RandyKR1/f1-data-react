-- PROTOTYPE — built as a pipeline test, not the final analysis.
--
-- mart_era_comparison: the same circuits in two seasons
--
-- Question: on circuits raced in two seasons, how did pole time, race pace, pit stops and
--           overtaking change (e.g. 2025, the last year of the 2022-2025 rules, against
--           2026, the first of the new rules)?
-- Grain:    mart_era_circuit_season: one row per (circuit_key, year), key (circuit_key, year)
--           mart_era_comparison: one row per (circuit_key, year_a, year_b) with
--             year_a < year_b, for every pair of seasons in which the circuit held a Race
--             with data. Written for any two seasons: add a season's data and its pairs
--             appear; nothing here names a year.
--
-- Method (per circuit and season; circuits matched on circuit_key, which stays the same
-- when the location name changes, e.g. Monaco / Monte Carlo)
-- - official_laps: the race's lap count from docs/reference/official_race_results.csv
--   (joined on the race's local date).
-- - pole_time: the official best time of qualifying P1 (Q3, else Q2, else Q1).
-- - median_clean_lap_top10: median clean race lap (fct_laps.is_clean_lap) of the drivers
--   who finished P1-P10.
-- - pit_stops_per_driver: pit-lane passes in the race (fct_pit_stops), excluding red-flag
--   stops (tyre changes during a suspension), pit-lane starts, and passes made while the
--   Safety Car led the whole field through the pit lane (an SC period with a race-control
--   message "... THROUGH THE PIT LANE"), unless the car came out on a different compound;
--   divided by the drivers who took the start (result_status not DNS or 'Missing from
--   results'). Evidence (6 December 2026): four races had the field driven through the pit
--   lane (Melbourne 2025 laps 2-4, Montréal 2025 laps 66-69, Monte Carlo 2026, Baku 2026),
--   159 passes; counted as stops they gave Melbourne 2025 4.3 and Montréal 2025 4.1 stops
--   per driver. Their stop_duration can't tell (null, or the same value for the whole
--   field, e.g. 2.4-2.5 s for 17 cars at Melbourne lap 4), and OpenF1 starts a new stint
--   for each pass, so the compound change is the only usable evidence of a tyre change.
-- - overtakes: OpenF1 overtakes in the race. Each overtake is matched to the lap each
--   driver was on at that moment (ASOF on lap start; lap 1 starts missing for 24 laps are
--   back-filled from lap 2's start minus the lap time) and removed, first reason wins:
--     'not racing'   before either driver's first lap or on a lap after the finish
--     'neutralized'  inside a Safety Car, VSC or red-flag period (neutral_periods)
--     'pit lap'      either driver on a pit in- or out-lap (positions change in the pits)
--   overtakes_on_track is what remains; the removed counts are kept per reason.
-- - Layout changes (mart_era_comparison): a different official lap count suggests a
--   different track length (race distance is fixed at about 305 km, so the lap count follows
--   the lap length). Evidence (6 December 2026): 3 of 19 shared circuits differ: Melbourne
--   57 -> 58, Montréal 70 -> 68, Spielberg 70 -> 71. A lap count also changes when a race is
--   shortened, so race control is checked for the two messages that shorten a race by a
--   lap: 'ABORTED START' and 'EXTRA FORMATION LAP' (start_procedure_messages). All three
--   differences are explained that way: Melbourne 2025 and Spielberg 2025 had an aborted
--   start (one lap fewer), Montréal 2026 two extra formation laps (two fewer).
--   layout_change_suspected = the lap count differs AND neither race had such a message.
--   lap_time_change_vs_typical (pole change minus the median circuit's, in percentage
--   points) is a second hint: a real length change would make it stand out.
--
-- Caveats
-- - One race per circuit and season: weather, Safety Cars and strategy differ race to race.
-- - Pit stops per driver include drive-through and stop-go penalties (pit-lane passes).
-- - Overtakes are OpenF1's position swaps from timing data, not broadcast "overtakes";
--   lap-1 swaps are kept.
-- - 2026: pole and pace also reflect the new cars, tyres and power units.

CREATE OR REPLACE TABLE mart_era_circuit_season AS
WITH races AS (
    SELECT s.session_key, s.meeting_key, s.year, s.circuit_key, s.circuit_short_name, s.local_date
    FROM dim_session AS s
    WHERE s.session_name = 'Race'
      AND EXISTS (SELECT 1 FROM fct_laps AS l WHERE l.session_key = s.session_key)
),
official AS (
    SELECT CAST(date AS DATE) AS local_date, laps
    FROM read_csv('docs/reference/official_race_results.csv', header = true)
),
pole AS (
    SELECT s.meeting_key, coalesce(r.q3_seconds, r.q2_seconds, r.q1_seconds) AS pole_time
    FROM fct_results AS r
    JOIN dim_session AS s USING (session_key)
    WHERE r.session_name = 'Qualifying' AND r.position = 1
),
pace AS (
    SELECT l.session_key, median(l.lap_duration) AS median_clean_lap_top10, count(*) AS clean_laps_top10
    FROM fct_laps AS l
    JOIN fct_results AS r ON r.session_key = l.session_key AND r.driver_number = l.driver_number
    WHERE l.session_type = 'Race' AND l.is_clean_lap AND r.position BETWEEN 1 AND 10
    GROUP BY l.session_key
),
sc_through_pit_lane AS (
    -- SC periods in which race control sent the field through the pit lane
    SELECT n.session_key, n.start_time, n.end_time
    FROM neutral_periods AS n
    WHERE n.period_type = 'SC'
      AND EXISTS (SELECT 1 FROM stg_race_control AS m
                  WHERE m.session_key = n.session_key AND m.message ILIKE '%THROUGH THE PIT LANE%'
                    AND m.date BETWEEN n.start_time AND n.end_time)
),
stops AS (
    SELECT p.session_key, p.driver_number, p.lap_number,
           EXISTS (SELECT 1 FROM sc_through_pit_lane AS w
                   WHERE w.session_key = p.session_key AND p.date BETWEEN w.start_time AND w.end_time) AS in_sc_pit_lane,
           -- compound before (stint covering the in-lap) and after (stint starting next lap)
           (SELECT max(s.compound) FROM stints_clean AS s WHERE s.session_key = p.session_key
              AND s.driver_number = p.driver_number AND p.lap_number BETWEEN s.lap_start AND s.lap_end) AS compound_before,
           (SELECT max(s.compound) FROM stints_clean AS s WHERE s.session_key = p.session_key
              AND s.driver_number = p.driver_number AND s.lap_start = p.lap_number + 1)            AS compound_after
    FROM fct_pit_stops AS p
    WHERE NOT p.is_red_flag_stop AND NOT p.is_pit_lane_start
),
pits AS (
    SELECT r.session_key,
           (SELECT count(*) FROM stops AS x WHERE x.session_key = r.session_key
              AND (NOT x.in_sc_pit_lane OR x.compound_before IS DISTINCT FROM x.compound_after))   AS pit_stops,
           (SELECT count(*) FROM stops AS x WHERE x.session_key = r.session_key
              AND x.in_sc_pit_lane AND x.compound_before IS NOT DISTINCT FROM x.compound_after)    AS sc_pit_lane_passes_removed,
           count(*) FILTER (WHERE r.result_status NOT IN ('DNS', 'Missing from results'))      AS starters
    FROM fct_results AS r
    WHERE r.session_name = 'Race'
    GROUP BY r.session_key
),
start_procedure AS (
    SELECT session_key, count(*) AS start_procedure_messages,
           string_agg(DISTINCT message, '; ') AS start_procedure_detail
    FROM stg_race_control
    WHERE message IN ('ABORTED START', 'EXTRA FORMATION LAP')
    GROUP BY session_key
),
lap_starts AS (
    SELECT session_key, driver_number, lap_number, is_pit_lap, is_after_finish,
           coalesce(date_start,
                    lead(date_start) OVER (PARTITION BY session_key, driver_number ORDER BY lap_number)
                        - to_microseconds(CAST(lap_duration * 1e6 AS BIGINT))) AS lap_start
    FROM fct_laps
    WHERE session_type = 'Race'
),
overtakes AS (
    SELECT o.session_key, o.date,
           a.lap_number AS lap_a, a.is_pit_lap AS pit_a, a.is_after_finish AS after_a,
           b.lap_number AS lap_b, b.is_pit_lap AS pit_b, b.is_after_finish AS after_b
    FROM stg_overtakes AS o
    ASOF LEFT JOIN lap_starts AS a
      ON a.session_key = o.session_key AND a.driver_number = o.overtaking_driver_number AND o.date >= a.lap_start
    ASOF LEFT JOIN lap_starts AS b
      ON b.session_key = o.session_key AND b.driver_number = o.overtaken_driver_number AND o.date >= b.lap_start
    WHERE o.session_key IN (SELECT session_key FROM races)
),
classified AS (
    SELECT session_key,
           CASE
               WHEN lap_a IS NULL OR lap_b IS NULL OR after_a OR after_b THEN 'not racing'
               WHEN EXISTS (SELECT 1 FROM neutral_periods AS n
                            WHERE n.session_key = o.session_key
                              AND o.date BETWEEN n.start_time AND n.end_time) THEN 'neutralized'
               WHEN coalesce(pit_a, false) OR coalesce(pit_b, false) THEN 'pit lap'
               ELSE 'on track'
           END AS reason
    FROM overtakes AS o
),
ot AS (
    SELECT session_key,
           count(*)                                         AS overtakes_all,
           count(*) FILTER (WHERE reason = 'on track')      AS overtakes_on_track,
           count(*) FILTER (WHERE reason = 'not racing')    AS removed_not_racing,
           count(*) FILTER (WHERE reason = 'neutralized')   AS removed_neutralized,
           count(*) FILTER (WHERE reason = 'pit lap')       AS removed_pit_lap
    FROM classified GROUP BY session_key
)
SELECT
    r.circuit_key, r.year, r.circuit_short_name, r.session_key AS race_session_key,
    o.laps                                      AS official_laps,
    p.pole_time,
    pc.median_clean_lap_top10, pc.clean_laps_top10,
    pt.pit_stops, pt.sc_pit_lane_passes_removed, pt.starters,
    pt.pit_stops / pt.starters                  AS pit_stops_per_driver,
    ot.overtakes_all, ot.overtakes_on_track,
    ot.removed_not_racing, ot.removed_neutralized, ot.removed_pit_lap,
    coalesce(sp.start_procedure_messages, 0)    AS start_procedure_messages,
    sp.start_procedure_detail
FROM races AS r
LEFT JOIN official AS o ON o.local_date = r.local_date
LEFT JOIN pole AS p ON p.meeting_key = r.meeting_key
LEFT JOIN pace AS pc ON pc.session_key = r.session_key
LEFT JOIN pits AS pt ON pt.session_key = r.session_key
LEFT JOIN ot ON ot.session_key = r.session_key
LEFT JOIN start_procedure AS sp ON sp.session_key = r.session_key
ORDER BY r.circuit_key, r.year;

CREATE OR REPLACE TABLE mart_era_comparison AS
WITH pairs AS (
    SELECT a.circuit_key, b.circuit_short_name, a.year AS year_a, b.year AS year_b,
           a.official_laps AS laps_a, b.official_laps AS laps_b,
           a.start_procedure_detail AS start_procedure_a, b.start_procedure_detail AS start_procedure_b,
           a.pole_time AS pole_a, b.pole_time AS pole_b,
           a.median_clean_lap_top10 AS pace_a, b.median_clean_lap_top10 AS pace_b,
           a.pit_stops_per_driver AS pits_a, b.pit_stops_per_driver AS pits_b,
           a.overtakes_on_track AS overtakes_a, b.overtakes_on_track AS overtakes_b,
           a.overtakes_all - a.overtakes_on_track AS overtakes_removed_a,
           b.overtakes_all - b.overtakes_on_track AS overtakes_removed_b,
           (b.pole_time - a.pole_time) / a.pole_time * 100 AS pole_change_pct
    FROM mart_era_circuit_season AS a
    JOIN mart_era_circuit_season AS b ON b.circuit_key = a.circuit_key AND a.year < b.year
)
SELECT
    circuit_key, circuit_short_name, year_a, year_b,
    laps_a, laps_b,
    laps_a IS DISTINCT FROM laps_b                          AS lap_count_differs,
    start_procedure_a, start_procedure_b,                   -- race-control evidence of a shortened race
    laps_a IS DISTINCT FROM laps_b
        AND start_procedure_a IS NULL AND start_procedure_b IS NULL AS layout_change_suspected,
    pole_a, pole_b, pole_b - pole_a                         AS pole_change_s, pole_change_pct,
    pole_change_pct - median(pole_change_pct) OVER (PARTITION BY year_a, year_b)
                                                            AS lap_time_change_vs_typical,  -- pp vs the median circuit
    pace_a, pace_b, pace_b - pace_a                         AS pace_change_s,
    (pace_b - pace_a) / pace_a * 100                        AS pace_change_pct,
    pits_a, pits_b, pits_b - pits_a                         AS pit_stops_per_driver_change,
    overtakes_a, overtakes_b, overtakes_b - overtakes_a     AS overtakes_change,
    overtakes_removed_a, overtakes_removed_b
FROM pairs
ORDER BY year_a, year_b, circuit_short_name;
