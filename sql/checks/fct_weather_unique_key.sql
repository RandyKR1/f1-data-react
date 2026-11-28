-- fct_weather: (session_key, date) is unique and never null. Returns violating rows (none = pass).
SELECT session_key, date, count(*) AS n FROM fct_weather GROUP BY session_key, date HAVING count(*) > 1
UNION ALL
SELECT session_key, date, 0 FROM fct_weather WHERE session_key IS NULL OR date IS NULL;
