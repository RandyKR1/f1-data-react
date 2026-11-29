-- severity: FAIL
-- description: staging: every stg_* table with a natural key has no duplicate or null key (key parts joined with || so a null part makes the key null).
-- stg_race_control has no natural key (only fully identical rows are removed), so it isn't listed.
WITH keys AS (
    SELECT 'stg_sessions' AS tbl, CAST(session_key AS VARCHAR) AS k FROM stg_sessions
    UNION ALL SELECT 'stg_meetings', CAST(meeting_key AS VARCHAR) FROM stg_meetings
    UNION ALL SELECT 'stg_drivers', session_key || '|' || driver_number FROM stg_drivers
    UNION ALL SELECT 'stg_laps', session_key || '|' || driver_number || '|' || lap_number FROM stg_laps
    UNION ALL SELECT 'stg_stints', session_key || '|' || driver_number || '|' || stint_number FROM stg_stints
    UNION ALL SELECT 'stg_pit', session_key || '|' || driver_number || '|' || lap_number FROM stg_pit
    UNION ALL SELECT 'stg_session_result', session_key || '|' || driver_number FROM stg_session_result
    UNION ALL SELECT 'stg_starting_grid', session_key || '|' || driver_number FROM stg_starting_grid
    UNION ALL SELECT 'stg_weather', session_key || '|' || date FROM stg_weather
    UNION ALL SELECT 'stg_position', session_key || '|' || date || '|' || driver_number FROM stg_position
    UNION ALL SELECT 'stg_team_radio', session_key || '|' || date || '|' || driver_number FROM stg_team_radio
    UNION ALL SELECT 'stg_overtakes', session_key || '|' || date || '|' || overtaking_driver_number || '|' || overtaken_driver_number FROM stg_overtakes
)
SELECT tbl, k, count(*) AS n FROM keys GROUP BY tbl, k HAVING count(*) > 1
UNION ALL
SELECT tbl, k, 0 FROM keys WHERE k IS NULL;
