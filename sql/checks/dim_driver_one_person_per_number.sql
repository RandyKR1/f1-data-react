-- severity: FAIL
-- description: dim_driver: within a season, a driver number always means one driver_key.
SELECT s.year, d.driver_number, list(DISTINCT slug(d.first_name || ' ' || d.last_name)) AS driver_keys
FROM stg_drivers AS d JOIN stg_sessions AS s USING (session_key)
GROUP BY s.year, d.driver_number HAVING count(DISTINCT slug(d.first_name || ' ' || d.last_name)) > 1;
