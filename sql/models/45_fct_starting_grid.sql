-- fct_starting_grid: the race starting grid, linked to the race it sets
--
-- Grain:       one row per driver per race grid
-- Natural key: (race_session_key, driver_number); also unique by
--              (qualifying_session_key, driver_number)
-- Built from:  stg_starting_grid, dim_session, dim_entry
-- Keys:        race_session_key and qualifying_session_key -> dim_session,
--              meeting_key -> dim_meeting, driver_key, team_key (as fct_stints)
--
-- OpenF1 files the grid under the QUALIFYING session's key. race_session_key
-- is the session named 'Race' in the same meeting (Qualifying -> Race). Each of
-- the 45 grids has exactly one such race. Checked: grid P1 is qualifying P1 in
-- 44 of 45 grids (one is reordered by a penalty); one grid driver isn't in his
-- race's driver list (Stroll, Barcelona 2025, P14: withdrew after qualifying).
--
-- Sprints, later: a Sprint's grid would be filed under the 'Sprint Qualifying'
-- session. The same rule then pairs by name within the meeting:
-- 'Sprint Qualifying' -> 'Sprint', 'Qualifying' -> 'Race'. Only Race and
-- Qualifying are ingested today, so only the second pairing exists.

CREATE OR REPLACE TABLE fct_starting_grid AS
SELECT
    r.session_key                 AS race_session_key,
    g.session_key                 AS qualifying_session_key,
    g.meeting_key,
    g.driver_number,
    e.driver_key,
    e.team_key,
    g.position                    AS grid_position,
    g.lap_duration                AS qualifying_lap_duration     -- the lap behind the slot (s)
FROM stg_starting_grid AS g
JOIN dim_session AS q
  ON q.session_key = g.session_key
JOIN dim_session AS r
  ON  r.meeting_key  = q.meeting_key
  AND r.session_name = CASE q.session_name WHEN 'Qualifying'        THEN 'Race'
                                           WHEN 'Sprint Qualifying' THEN 'Sprint' END
LEFT JOIN dim_entry AS e
  ON e.meeting_key = g.meeting_key AND e.driver_number = g.driver_number;
