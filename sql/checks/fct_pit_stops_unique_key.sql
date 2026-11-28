-- fct_pit_stops: (session_key, driver_number, lap_number) is unique and never null. Returns violating rows (none = pass).
SELECT session_key, driver_number, lap_number, count(*) AS n FROM fct_pit_stops GROUP BY session_key, driver_number, lap_number HAVING count(*) > 1
UNION ALL
SELECT session_key, driver_number, lap_number, 0 FROM fct_pit_stops WHERE session_key IS NULL OR driver_number IS NULL OR lap_number IS NULL;
