-- severity: FAIL
-- description: fct_results: every row has a result_status.
SELECT session_key, driver_key FROM fct_results WHERE result_status IS NULL;
