-- severity: FAIL
-- description: dim_entry: every entry's meeting, driver and team exist in their dimensions.
SELECT e.meeting_key, e.driver_key, e.team_key FROM dim_entry AS e
WHERE e.meeting_key NOT IN (SELECT meeting_key FROM dim_meeting)
   OR e.driver_key  NOT IN (SELECT driver_key FROM dim_driver)
   OR e.team_key    NOT IN (SELECT team_key FROM dim_team);
