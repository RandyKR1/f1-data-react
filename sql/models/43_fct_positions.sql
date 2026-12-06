-- fct_positions: live running positions, linked to the dimensions
--
-- Grain:       one row per driver per position update per session
-- Natural key: (session_key, date, driver_number)
-- Built from:  position_clean (5 impossible P23 rows removed), dim_session,
--              dim_entry
-- Keys:        session_key, meeting_key, driver_key, team_key (as fct_stints)
-- A row is written each time a driver's position changes; a driver's
-- position holds until their next row.

CREATE OR REPLACE TABLE fct_positions AS
SELECT
    p.session_key,
    p.meeting_key,
    s.session_name,
    p.driver_number,
    e.driver_key,
    e.team_key,
    p.date,
    p.position,
    p.source_row                -- position in the source file (API order)
FROM position_clean AS p
JOIN dim_session AS s USING (session_key)
LEFT JOIN dim_entry AS e
  ON e.meeting_key = p.meeting_key AND e.driver_number = p.driver_number;
