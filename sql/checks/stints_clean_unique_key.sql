-- severity: FAIL
-- description: stints_clean: (session_key, driver_number, stint_number) is unique and never null.
SELECT session_key, driver_number, stint_number, count(*) AS n FROM stints_clean GROUP BY ALL HAVING count(*) > 1
UNION ALL
SELECT session_key, driver_number, stint_number, 0 FROM stints_clean WHERE session_key IS NULL OR driver_number IS NULL OR stint_number IS NULL;
