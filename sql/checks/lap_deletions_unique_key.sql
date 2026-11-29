-- severity: FAIL
-- description: lap_deletions: (session_key, date, message) is unique and never null.
SELECT session_key, date, message, count(*) AS n FROM lap_deletions GROUP BY ALL HAVING count(*) > 1
UNION ALL
SELECT session_key, date, message, 0 FROM lap_deletions WHERE session_key IS NULL OR date IS NULL OR message IS NULL;
