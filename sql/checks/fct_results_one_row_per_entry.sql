-- severity: FAIL
-- description: fct_results: every entered driver has exactly one row in the weekend's Race and Qualifying (sessions present), and every row belongs to an entry.
SELECT e.meeting_key, e.driver_key, s.session_key, count(f.session_key) AS rows_found
FROM dim_entry AS e
JOIN dim_session AS s ON s.meeting_key = e.meeting_key AND s.session_name IN ('Race', 'Qualifying')
 AND EXISTS (SELECT 1 FROM stg_drivers AS d WHERE d.session_key = s.session_key)   -- sessions present
LEFT JOIN fct_results AS f ON f.session_key = s.session_key AND f.driver_key = e.driver_key
GROUP BY e.meeting_key, e.driver_key, s.session_key HAVING count(f.session_key) <> 1
UNION ALL
SELECT f.meeting_key, f.driver_key, f.session_key, -1 FROM fct_results AS f
WHERE NOT EXISTS (SELECT 1 FROM dim_entry AS e WHERE e.meeting_key = f.meeting_key AND e.driver_key = f.driver_key);
