-- severity: FAIL
-- description: fct_starting_grid: rows link to their dimensions; race key is a Race and qualifying key a Qualifying of the same meeting.
SELECT g.race_session_key, g.qualifying_session_key, g.driver_key, g.team_key FROM fct_starting_grid AS g
LEFT JOIN dim_session AS r ON r.session_key = g.race_session_key
LEFT JOIN dim_session AS q ON q.session_key = g.qualifying_session_key
WHERE r.session_key IS NULL OR q.session_key IS NULL
   OR r.session_name <> 'Race' OR q.session_name <> 'Qualifying'
   OR r.meeting_key <> g.meeting_key OR q.meeting_key <> g.meeting_key
   OR g.driver_key IS NULL OR g.driver_key NOT IN (SELECT driver_key FROM dim_driver)
   OR g.team_key IS NULL OR g.team_key NOT IN (SELECT team_key FROM dim_team);
