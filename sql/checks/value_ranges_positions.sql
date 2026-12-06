-- severity: FAIL
-- description: positions, result positions and grid slots are between 1 and the weekend's field size (dim_entry count).
-- The field size is the qualifying entry list, not the session's own driver list: Barcelona
-- 2025's race list has 19 drivers (Stroll withdrew) but the grid still runs to P20 (Tsunoda).
-- Evidence (29 Nov 2026): 0 rows outside the range; position_clean already
-- removed the five P23 rows in 22-car races.
WITH field AS (
    SELECT meeting_key, count(*) AS field_size FROM dim_entry GROUP BY meeting_key
),
vals AS (
    SELECT 'fct_positions' AS tbl, session_key, meeting_key, driver_number, position AS value FROM fct_positions
    UNION ALL SELECT 'position_clean', session_key, meeting_key, driver_number, position FROM position_clean
    UNION ALL SELECT 'fct_results', session_key, meeting_key, driver_number, position FROM fct_results WHERE position IS NOT NULL
    UNION ALL SELECT 'fct_starting_grid', race_session_key, meeting_key, driver_number, grid_position FROM fct_starting_grid WHERE grid_position IS NOT NULL
)
SELECT v.tbl, v.session_key, v.driver_number, v.value, f.field_size
FROM vals AS v
LEFT JOIN field AS f USING (meeting_key)
WHERE f.field_size IS NULL OR v.value < 1 OR v.value > f.field_size;
