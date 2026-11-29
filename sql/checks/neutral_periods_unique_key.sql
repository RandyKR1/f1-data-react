-- severity: FAIL
-- description: neutral_periods: (session_key, period_type, start_time) is unique and never null.
SELECT session_key, period_type, start_time, count(*) AS n FROM neutral_periods GROUP BY ALL HAVING count(*) > 1
UNION ALL
SELECT session_key, period_type, start_time, 0 FROM neutral_periods WHERE session_key IS NULL OR period_type IS NULL OR start_time IS NULL;
