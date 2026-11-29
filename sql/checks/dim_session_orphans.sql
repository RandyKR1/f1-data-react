-- severity: FAIL
-- description: dim_session: every session's meeting is in dim_meeting and its year in dim_season.
SELECT s.session_key, s.meeting_key, s.year FROM dim_session AS s
WHERE s.meeting_key NOT IN (SELECT meeting_key FROM dim_meeting)
   OR s.year NOT IN (SELECT year FROM dim_season);
