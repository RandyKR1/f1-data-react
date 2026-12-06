-- severity: FAIL
-- description: fct_pit_stops: every row links to dim_session, dim_meeting, dim_driver and dim_team.
SELECT f.session_key, f.meeting_key, f.driver_key, f.team_key FROM fct_pit_stops AS f
WHERE f.session_key NOT IN (SELECT session_key FROM dim_session)
   OR f.meeting_key NOT IN (SELECT meeting_key FROM dim_meeting)
   OR f.driver_key IS NULL OR f.driver_key NOT IN (SELECT driver_key FROM dim_driver)
   OR f.team_key IS NULL OR f.team_key NOT IN (SELECT team_key FROM dim_team);
