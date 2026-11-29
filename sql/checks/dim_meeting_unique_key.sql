-- severity: FAIL
-- description: dim_meeting: meeting_key is unique.
SELECT meeting_key, count(*) AS n FROM dim_meeting GROUP BY meeting_key HAVING count(*) > 1;
