-- severity: FAIL
-- description: dim_driver: every staged driver row maps to a dim_driver row.
SELECT DISTINCT d.session_key, d.driver_number, d.first_name, d.last_name FROM stg_drivers AS d
WHERE slug(d.first_name || ' ' || d.last_name) NOT IN (SELECT driver_key FROM dim_driver);
