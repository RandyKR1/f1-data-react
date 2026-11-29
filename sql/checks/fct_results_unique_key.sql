-- fct_results: (session_key, driver_key) is unique and never null. Returns violating rows (none = pass).
SELECT session_key, driver_key, count(*) AS n FROM fct_results GROUP BY session_key, driver_key HAVING count(*) > 1
UNION ALL
SELECT session_key, driver_key, 0 FROM fct_results WHERE session_key IS NULL OR driver_key IS NULL;
