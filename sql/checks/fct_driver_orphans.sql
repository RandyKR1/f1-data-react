-- severity: FAIL
-- description: every driver_number in the facts and cleaned tables is in that session's driver list (stg_drivers).
-- Driver numbers are only unique within a session, so the check is per session. Two facts are
-- compared with the weekend's entry list (dim_entry) instead: fct_results has a row for every
-- entered driver by design (Stroll, Barcelona 2025 Race, is there as 'Missing from results'; he
-- isn't in the race's driver list), and the grid is filed under the qualifying session.
-- Evidence (29 Nov 2026): 0 such rows; stints_clean and pit_clean already removed the stray
-- Spielberg 2025 stints and the #236 pit row, so this guards those rules.
WITH facts AS (
    SELECT 'fct_laps' AS tbl, session_key, driver_number FROM fct_laps
    UNION ALL SELECT 'fct_stints', session_key, driver_number FROM fct_stints
    UNION ALL SELECT 'fct_pit_stops', session_key, driver_number FROM fct_pit_stops
    UNION ALL SELECT 'fct_positions', session_key, driver_number FROM fct_positions
    UNION ALL SELECT 'stints_clean', session_key, driver_number FROM stints_clean
    UNION ALL SELECT 'pit_clean', session_key, driver_number FROM pit_clean
    UNION ALL SELECT 'position_clean', session_key, driver_number FROM position_clean
)
SELECT tbl, session_key, driver_number, count(*) AS n_rows
FROM facts AS f
WHERE NOT EXISTS (SELECT 1 FROM stg_drivers AS d
                  WHERE d.session_key = f.session_key AND d.driver_number = f.driver_number)
GROUP BY ALL
UNION ALL
SELECT tbl, session_key, driver_number, count(*)
FROM (SELECT 'fct_starting_grid' AS tbl, race_session_key AS session_key, meeting_key, driver_number FROM fct_starting_grid
      UNION ALL
      SELECT 'fct_results', session_key, meeting_key, driver_number FROM fct_results) AS g
WHERE NOT EXISTS (SELECT 1 FROM dim_entry AS e
                  WHERE e.meeting_key = g.meeting_key AND e.driver_number = g.driver_number)
GROUP BY ALL;
