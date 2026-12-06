-- severity: FAIL
-- description: dim_entry: (meeting_key, driver_key) is unique, and so is (meeting_key, driver_number).
SELECT meeting_key, driver_key AS who, count(*) AS n FROM dim_entry GROUP BY meeting_key, driver_key HAVING count(*) > 1
UNION ALL
SELECT meeting_key, CAST(driver_number AS VARCHAR), count(*) FROM dim_entry GROUP BY meeting_key, driver_number HAVING count(*) > 1;
