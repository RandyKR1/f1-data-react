-- severity: FAIL
-- description: pit_clean: (session_key, driver_number, lap_number) is unique and never null.
SELECT session_key, driver_number, lap_number, count(*) AS n FROM pit_clean GROUP BY ALL HAVING count(*) > 1
UNION ALL
SELECT session_key, driver_number, lap_number, 0 FROM pit_clean WHERE session_key IS NULL OR driver_number IS NULL OR lap_number IS NULL;
