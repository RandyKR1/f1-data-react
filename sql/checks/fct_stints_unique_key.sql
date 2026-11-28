-- fct_stints: (session_key, driver_number, stint_number) is unique and never null. Returns violating rows (none = pass).
SELECT session_key, driver_number, stint_number, count(*) AS n FROM fct_stints GROUP BY session_key, driver_number, stint_number HAVING count(*) > 1
UNION ALL
SELECT session_key, driver_number, stint_number, 0 FROM fct_stints WHERE session_key IS NULL OR driver_number IS NULL OR stint_number IS NULL;
