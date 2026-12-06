-- severity: FAIL
-- description: fct_laps: no zero, negative or physically impossible lap or sector times, and no lap beyond the garage-time / red-flag range.
-- Evidence (29 Nov 2026, 63,629 timed laps):
--   fastest lap 63.971 s (Spielberg 2025 Qualifying; the shortest lap of the calendar),
--     so under 55 s is impossible on any current circuit;
--   no lap or sector time is zero or negative (shortest sector 15.941 s);
--   qualifying laps with garage time reach 1,964.7 s, and every qualifying lap at or above
--     2.15 x the session's fastest is is_garage_time (0 exceptions);
--   race laps over 600 s: 79, all is_neutralized (76 red-flag laps up to 2,434.2 s at
--     Mexico City 2026, 3 SC/VSC laps of 861-1,168 s at Barcelona and Melbourne 2026).
-- Rules (each row is one broken rule):
--   lap or sector time <= 0                                      'not positive'
--   lap time < 55 s                                              'faster than possible'
--   lap time > 3,600 s (an hour: beyond any garage or red-flag
--     lap seen, 2,434 s at most)                                 'over an hour'
--   race lap > 600 s that isn't neutralized                      'slow race lap, not neutralized'
--   qualifying lap >= 2.15 x the session's fastest without
--     is_garage_time (the flag's own rule must hold)             'garage time not flagged'
WITH fastest AS (
    SELECT session_key, min(lap_duration) AS fastest FROM fct_laps GROUP BY session_key
)
SELECT l.session_key, l.driver_number, l.lap_number, l.lap_duration,
       CASE
           WHEN l.lap_duration <= 0 OR l.duration_sector_1 <= 0
             OR l.duration_sector_2 <= 0 OR l.duration_sector_3 <= 0 THEN 'not positive'
           WHEN l.lap_duration < 55 THEN 'faster than possible'
           WHEN l.lap_duration > 3600 THEN 'over an hour'
           WHEN l.session_type = 'Race' AND l.lap_duration > 600
                AND NOT l.is_neutralized THEN 'slow race lap, not neutralized'
           ELSE 'garage time not flagged'
       END AS problem
FROM fct_laps AS l
JOIN fastest AS f USING (session_key)
WHERE l.lap_duration <= 0 OR l.duration_sector_1 <= 0 OR l.duration_sector_2 <= 0 OR l.duration_sector_3 <= 0
   OR l.lap_duration < 55
   OR l.lap_duration > 3600
   OR (l.session_type = 'Race' AND l.lap_duration > 600 AND NOT l.is_neutralized)
   OR (l.session_type = 'Qualifying' AND l.lap_duration >= 2.15 * f.fastest AND NOT l.is_garage_time);
