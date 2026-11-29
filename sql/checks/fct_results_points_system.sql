-- fct_results: race points follow the standard system (25-18-15-12-10-8-6-4-2-1 for P1-P10,
-- 0 otherwise; no fastest-lap point, abolished for 2025). Rows with a result only.
SELECT session_key, driver_key, position, points FROM fct_results
WHERE session_name = 'Race' AND has_result_row
  AND points IS DISTINCT FROM coalesce([25, 18, 15, 12, 10, 8, 6, 4, 2, 1][position], 0);
