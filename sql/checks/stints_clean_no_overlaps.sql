-- severity: FAIL
-- description: stints_clean: no two stints of a driver share a lap, and none runs backwards, unless the driver is marked stint_reliable = false.
-- Uses the final lap_end (after the DNF extension), so it also catches an extension that
-- runs into another stint. Evidence (29 Nov 2026): one overlap, Melbourne 2025 #30 stints
-- 2 and 4 (both lap 2), already marked unreliable by rule 4; 0 among reliable stints.
SELECT a.session_key, a.driver_number, a.stint_number, b.stint_number AS other_stint,
       a.lap_start, a.lap_end, b.lap_start AS other_start, b.lap_end AS other_end, 'overlap' AS problem
FROM stints_clean AS a
JOIN stints_clean AS b
  ON  b.session_key = a.session_key AND b.driver_number = a.driver_number
  AND a.stint_number < b.stint_number
  AND a.lap_start <= b.lap_end AND b.lap_start <= a.lap_end
WHERE a.stint_reliable OR b.stint_reliable
UNION ALL
SELECT session_key, driver_number, stint_number, NULL, lap_start, lap_end, NULL, NULL, 'backwards'
FROM stints_clean
WHERE lap_end < lap_start AND stint_reliable;
