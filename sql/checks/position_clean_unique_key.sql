-- severity: FAIL
-- description: position_clean: (session_key, date, driver_number) is unique and never null.
SELECT session_key, date, driver_number, count(*) AS n FROM position_clean GROUP BY ALL HAVING count(*) > 1
UNION ALL
SELECT session_key, date, driver_number, 0 FROM position_clean WHERE session_key IS NULL OR date IS NULL OR driver_number IS NULL;
