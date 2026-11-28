-- fct_positions: (session_key, date, driver_number) is unique and never null. Returns violating rows (none = pass).
SELECT session_key, date, driver_number, count(*) AS n FROM fct_positions GROUP BY session_key, date, driver_number HAVING count(*) > 1
UNION ALL
SELECT session_key, date, driver_number, 0 FROM fct_positions WHERE session_key IS NULL OR date IS NULL OR driver_number IS NULL;
