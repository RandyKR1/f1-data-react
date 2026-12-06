-- severity: FAIL
-- description: fct_results: every race present matches the official winner, team and lap count in docs/reference/official_race_results.csv; with --full-scope, every official race must be present too.
-- Matched on the race's local date. Races present but not in the reference (a new race the
-- file doesn't list yet, e.g. Lusail or Abu Dhabi) are reported by
-- fct_results_races_in_reference (WARN), not here.
WITH official AS (
    SELECT CAST(date AS DATE) AS local_date, winner, team, laps
    FROM read_csv('docs/reference/official_race_results.csv', header = true)
),
ours AS (
    SELECT s.local_date, d.first_name || ' ' || d.last_name AS winner, t.team_name AS team, f.number_of_laps AS laps
    FROM fct_results AS f
    JOIN dim_session AS s ON s.session_key = f.session_key
    JOIN dim_driver AS d ON d.driver_key = f.driver_key
    JOIN dim_team AS t ON t.team_key = f.team_key
    WHERE f.session_name = 'Race' AND f.position = 1
)
SELECT 'winner, team or laps differ' AS problem, o.local_date, o.winner, o.team, o.laps
FROM official AS o
JOIN ours AS u ON u.local_date = o.local_date          -- races present in both
WHERE NOT (strip_accents(u.winner) = strip_accents(o.winner) AND u.team = o.team AND u.laps = o.laps)
UNION ALL
SELECT 'official race not present', o.local_date, o.winner, o.team, o.laps   -- completeness
FROM official AS o
WHERE coalesce(getvariable('full_scope'), true)
  AND NOT EXISTS (SELECT 1 FROM ours AS u WHERE u.local_date = o.local_date);
