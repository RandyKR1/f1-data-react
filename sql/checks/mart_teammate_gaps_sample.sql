-- severity: FAIL
-- description: mart_teammate_gaps: each pair's sessions_compared and meets_min_sample (>= 5) match the session rows, both directions exist, and no excluded (null-position) driver is compared.
WITH counted AS (
    SELECT year, team_key, driver_key, teammate_key, count(*) AS n
    FROM mart_teammate_gaps_by_session WHERE driver_key < teammate_key GROUP BY ALL
)
SELECT 'count mismatch' AS problem, g.year, g.driver_key, g.teammate_key, g.sessions_compared AS value
FROM mart_teammate_gaps AS g
LEFT JOIN counted AS c USING (year, team_key, driver_key, teammate_key)
WHERE c.n IS DISTINCT FROM g.sessions_compared OR g.meets_min_sample <> (g.sessions_compared >= 5)
UNION ALL
SELECT 'missing mirror row', s.year, s.driver_key, s.teammate_key, s.session_key
FROM mart_teammate_gaps_by_session AS s
WHERE NOT EXISTS (SELECT 1 FROM mart_teammate_gaps_by_session AS m
                  WHERE m.session_key = s.session_key AND m.driver_key = s.teammate_key AND m.teammate_key = s.driver_key)
UNION ALL
SELECT 'null-position driver compared', s.year, s.driver_key, s.teammate_key, s.session_key
FROM mart_teammate_gaps_by_session AS s
JOIN fct_results AS r ON r.session_key = s.session_key AND r.driver_key = s.driver_key
WHERE r.position IS NULL;
