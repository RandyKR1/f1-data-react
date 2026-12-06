-- fct_pit_stops: pit-lane passes, linked to the dimensions
--
-- Grain:       one row per pit-lane pass per driver per session
-- Natural key: (session_key, driver_number, lap_number)
-- Built from:  pit_clean (car #236 removed), neutral_periods, dim_session,
--              dim_entry
-- Keys:        session_key, meeting_key, driver_key, team_key (as fct_stints)
--
-- lane_duration: pit entry to pit exit (s). stop_duration: stationary time
-- (s); empty in qualifying and before late 2024. In races lap_number is the
-- in-lap; in qualifying it's the out-lap (see fct_laps).
--
-- is_red_flag_stop: the car was in the pit lane during a red flag. These
-- rows are kept (not removed) but flagged, because their lane_duration is
-- the stoppage (~1,800-2,200 s), not a pit stop. Rule: the window
-- date ± lane_duration overlaps a RED period in neutral_periods.
-- Evidence (27-28 November 2026): pit.date isn't consistent for red-flag
-- stops. For normal race stops it's ~20 s after the in-lap ends (median; 5th-
-- 95th pct 0.7-30 s); at Monza and Zandvoort 2026 it's the pit EXIT, one
-- lane_duration after the in-lap (Monza: dates 13:39:08-13:40:00, right after
-- the 13:39:00 resumption, lane ~1,840 s); at Monte Carlo 2026 it's the entry.
-- Checking date alone misses all of Monza; the ± window catches Monza 21,
-- Zandvoort 21, Monte Carlo 16 and Mexico City 19, and leaves out Barcelona
-- 2026's 778 s repair stop (no red flag). is_pit_lane_start marks the 9
-- race pit rows with no lane_duration (Mexico City 2026 lap-1 pit-lane starts).

CREATE OR REPLACE TABLE fct_pit_stops AS
SELECT
    p.session_key,
    p.meeting_key,
    s.session_name,
    p.driver_number,
    e.driver_key,
    e.team_key,
    p.lap_number,
    p.date,
    p.lane_duration,
    p.stop_duration,
    EXISTS (
        SELECT 1 FROM neutral_periods AS np
        WHERE np.session_key = p.session_key
          AND np.period_type = 'RED'
          AND p.date - to_microseconds(CAST(round(coalesce(p.lane_duration, 0) * 1e6) AS BIGINT)) <= np.end_time
          AND p.date + to_microseconds(CAST(round(coalesce(p.lane_duration, 0) * 1e6) AS BIGINT)) >= np.start_time
    )                                                               AS is_red_flag_stop,
    s.session_type = 'Race' AND p.lane_duration IS NULL             AS is_pit_lane_start
FROM pit_clean AS p
JOIN dim_session AS s USING (session_key)
LEFT JOIN dim_entry AS e
  ON e.meeting_key = p.meeting_key AND e.driver_number = p.driver_number;
