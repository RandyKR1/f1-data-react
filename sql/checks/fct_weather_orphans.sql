-- severity: FAIL
-- description: fct_weather: every reading links to dim_session and dim_meeting.
SELECT w.session_key, w.meeting_key FROM fct_weather AS w
WHERE w.session_key NOT IN (SELECT session_key FROM dim_session)
   OR w.meeting_key NOT IN (SELECT meeting_key FROM dim_meeting);
