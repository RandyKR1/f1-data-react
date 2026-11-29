-- severity: FAIL
-- description: dim_driver: driver_key is unique.
SELECT driver_key, count(*) AS n FROM dim_driver GROUP BY driver_key HAVING count(*) > 1;
