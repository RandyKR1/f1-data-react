-- severity: FAIL
-- description: dim_entry: every driver in a Race's driver list has an entry for that weekend.
SELECT r.session_key, d.driver_number FROM stg_drivers AS d
JOIN stg_sessions AS r ON r.session_key = d.session_key AND r.session_name = 'Race'
WHERE NOT EXISTS (SELECT 1 FROM dim_entry AS e WHERE e.meeting_key = r.meeting_key AND e.driver_number = d.driver_number);
