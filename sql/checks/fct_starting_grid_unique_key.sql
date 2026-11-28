-- fct_starting_grid: (race_session_key, driver_number) is unique and never null. Returns violating rows (none = pass).
SELECT race_session_key, driver_number, count(*) AS n FROM fct_starting_grid GROUP BY race_session_key, driver_number HAVING count(*) > 1
UNION ALL
SELECT race_session_key, driver_number, 0 FROM fct_starting_grid WHERE race_session_key IS NULL OR driver_number IS NULL;
