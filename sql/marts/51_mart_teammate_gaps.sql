-- PROTOTYPE — built as a pipeline test, not the final analysis.
--
-- mart_teammate_gaps: qualifying pace between teammates
--
-- Question: how far apart are teammates in qualifying, per pair and season?
-- Grain:    mart_teammate_gaps_by_session: one row per driver per Qualifying session
--             (both directions of each pair), key (session_key, driver_key)
--           mart_teammate_gaps: one row per pair per season, key (year, team_key,
--             driver_key, teammate_key), driver_key < teammate_key
--
-- Method
-- 1. Teammates: the two drivers of the same team_key in dim_entry for the weekend (every
--    team has exactly two entries per weekend). Pairs change with seat moves (e.g. Red
--    Bull 2025: Verstappen with Lawson, then Tsunoda).
-- 2. Each driver's time per qualifying part (Q1/Q2/Q3): the best flying lap in that part
--    (fct_laps.is_clean_lap in qualifying: a flying lap, not deleted, no garage time),
--    checked against the official Q times in the results (fct_results.q1/q2/q3_seconds).
--    Evidence (6 December 2026): the two agree in 2,009 of 2,010 cases. Rules:
--      lap and official agree                      -> the lap time   ('flying lap')
--      official time but no lap, or they disagree  -> official time  ('official ...'):
--        Baku 2025 (9900) has no laps at all, so all its times are official; Bortoleto,
--        São Paulo 2026 Q1 (wet lap not flagged flying); Bearman, Imola 2025 Q1 (his
--        76.077 lap was put under review after the session and not counted; official
--        76.918)
--      lap but no official time for that part      -> not used: the time didn't count
--        (Hülkenberg, Sakhir 2025 Q2, time deleted for track limits)
-- 3. Drivers whose qualifying position is null are left out, and so is their teammate for
--    that session: 'Excluded' (5: Sainz and Albon Marina Bay 2025, Hadjar Miami 2026,
--    Lawson Mexico City 2026, Bearman Las Vegas 2026) and those with no time (DNS,
--    Missing from results, No time, RT, and DNF in qualifying without a position).
-- 4. The part compared is the highest part (Q3 > Q2 > Q1) in which both have a time;
--    gap_pct = (driver - teammate) / teammate * 100 (negative = driver faster).
-- 5. Summary: median gap_pct per pair per season, with the number of sessions compared
--    and how often the driver was faster.
-- 6. Minimum sample: meets_min_sample = sessions_compared >= 5. Evidence (6 December
--    2026): a pair's gap varies from session to session with a median standard deviation
--    of 0.51 percentage points (90th percentile 0.85), so 5 sessions give an error of
--    about 0.23 points on the pair's typical gap, small enough to tell 0.5% apart from
--    zero. The 22 pairs that qualify have 6-24 sessions; the 6 below 5 are seat swaps and
--    stand-ins (kept, but marked).
--
-- Caveats
-- - Different parts can mean different track conditions only between sessions, never
--   inside one comparison (both times come from the same part).
-- - A driver who crashed or had a failure has a slow time in a part they did reach;
--   medians limit the effect but don't remove it.
-- - Small samples for short-lived pairs (stand-ins, seat swaps): see sessions_compared.

CREATE OR REPLACE TABLE mart_teammate_gaps_by_session AS
WITH best_lap AS (
    SELECT session_key, driver_number, qualifying_part AS part, min(lap_duration) AS lap_time
    FROM fct_laps
    WHERE session_type = 'Qualifying' AND is_clean_lap
    GROUP BY ALL
),
official AS (
    SELECT session_key, driver_number, driver_key, team_key, meeting_key, position,
           unnest([1, 2, 3])                            AS part,
           unnest([q1_seconds, q2_seconds, q3_seconds]) AS official_time
    FROM fct_results
    WHERE session_name = 'Qualifying'
),
part_times AS (
    -- Method 2: one time per driver and part
    SELECT o.session_key, o.meeting_key, o.driver_number, o.driver_key, o.team_key,
           o.position, o.part,
           CASE WHEN o.official_time IS NULL THEN NULL                  -- didn't count
                WHEN b.lap_time IS NULL OR abs(b.lap_time - o.official_time) >= 0.0015
                     THEN o.official_time
                ELSE b.lap_time END AS part_time,
           CASE WHEN o.official_time IS NULL THEN NULL
                WHEN b.lap_time IS NULL AND o.session_key = 9900 THEN 'official (no laps data, Baku 2025)'
                WHEN b.lap_time IS NULL THEN 'official (no flying lap)'
                WHEN abs(b.lap_time - o.official_time) >= 0.0015 THEN 'official (lap not counted)'
                ELSE 'flying lap' END AS time_source
    FROM official AS o
    LEFT JOIN best_lap AS b USING (session_key, driver_number, part)
),
pairs AS (
    -- Method 1 and 3: teammates from dim_entry, both with a qualifying position
    SELECT e.year, e.meeting_key, e.qualifying_session_key AS session_key, e.team_key,
           e.driver_key, t.driver_key AS teammate_key
    FROM dim_entry AS e
    JOIN dim_entry AS t
      ON t.meeting_key = e.meeting_key AND t.team_key = e.team_key AND t.driver_key <> e.driver_key
    WHERE EXISTS (SELECT 1 FROM fct_results AS r WHERE r.session_key = e.qualifying_session_key
                    AND r.driver_key = e.driver_key AND r.position IS NOT NULL)
      AND EXISTS (SELECT 1 FROM fct_results AS r WHERE r.session_key = e.qualifying_session_key
                    AND r.driver_key = t.driver_key AND r.position IS NOT NULL)
),
compared AS (
    -- Method 4: the highest part where both have a time
    SELECT p.*, d.part, d.part_time AS driver_time, m.part_time AS teammate_time,
           d.time_source AS driver_time_source, m.time_source AS teammate_time_source
    FROM pairs AS p
    JOIN part_times AS d ON d.session_key = p.session_key AND d.driver_key = p.driver_key
    JOIN part_times AS m ON m.session_key = p.session_key AND m.driver_key = p.teammate_key
                        AND m.part = d.part
    WHERE d.part_time IS NOT NULL AND m.part_time IS NOT NULL
    QUALIFY d.part = max(d.part) OVER (PARTITION BY p.session_key, p.driver_key)
)
SELECT year, meeting_key, session_key, team_key, driver_key, teammate_key,
       'Q' || part AS part_compared,
       driver_time, teammate_time,
       (driver_time - teammate_time) / teammate_time * 100 AS gap_pct,
       driver_time_source, teammate_time_source
FROM compared
ORDER BY session_key, team_key, driver_key;

CREATE OR REPLACE TABLE mart_teammate_gaps AS
SELECT year, team_key, driver_key, teammate_key,
       count(*)                                  AS sessions_compared,
       count(*) >= 5                             AS meets_min_sample,   -- method 6
       median(gap_pct)                           AS median_gap_pct,
       avg(gap_pct)                              AS mean_gap_pct,
       count(*) FILTER (WHERE gap_pct < 0)       AS sessions_driver_faster,
       count(*) FILTER (WHERE driver_time_source <> 'flying lap'
                           OR teammate_time_source <> 'flying lap') AS sessions_with_official_times
FROM mart_teammate_gaps_by_session
WHERE driver_key < teammate_key          -- one row per pair (the other direction mirrors it)
GROUP BY year, team_key, driver_key, teammate_key
ORDER BY year, team_key, driver_key;
