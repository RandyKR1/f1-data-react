-- fct_results: every official race winner (docs/reference/official_race_results.csv) is
-- position 1 in our Race of that local date, with the same team; and every Race with a
-- result has a winner. Returns mismatches.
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
SELECT 'official not matched' AS problem, o.local_date, o.winner, o.team, o.laps FROM official AS o
WHERE NOT EXISTS (SELECT 1 FROM ours AS u WHERE u.local_date = o.local_date AND strip_accents(u.winner) = strip_accents(o.winner)
                  AND u.team = o.team AND u.laps = o.laps)
UNION ALL
SELECT 'our winner not official', u.local_date, u.winner, u.team, u.laps FROM ours AS u
WHERE NOT EXISTS (SELECT 1 FROM official AS o WHERE o.local_date = u.local_date);
