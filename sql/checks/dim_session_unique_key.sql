-- severity: FAIL
-- description: dim_session: session_key is unique.
SELECT session_key, count(*) AS n FROM dim_session GROUP BY session_key HAVING count(*) > 1;
