-- PROTOTYPE — built as a pipeline test, not the final analysis.
--
-- mart_tyre_degradation: how fast each tyre compound loses time with age, per season and circuit
--
-- Question: in a race, how many seconds per lap does a tyre lose as it ages, by season,
--           circuit and compound, once the effect of fuel burn is taken out?
-- Grain:    one row per (year, circuit_key, compound)
-- Key:      (year, circuit_key, compound)
-- Also builds mart_fuel_effect: one row per year, the fuel (race-progress) effect used.
--
-- Laps used: Race sessions, is_clean_lap (timed, not pit / lap 1 / neutralized / deleted /
-- outlier / after the finish), stint_reliable, and a known compound.
--
-- Method
-- 1. slope = regr_slope(lap_duration, tyre_age_on_lap) and r2 = regr_r2(...), pooled over
--    all such laps of the season, circuit and compound (seconds per lap of tyre age).
-- 2. Fuel correction. A car burns fuel all race, so it gets lighter and faster lap by lap
--    while the tyre gets older; inside a stint both rise by one per lap, so the raw slope
--    is tyre wear PLUS fuel gain (and the raw slopes come out near zero). They separate only
--    where tyre age resets at a pit stop while the race lap keeps counting. So, per season,
--    fit lap_duration ~ b_age * tyre_age + b_fuel * lap_number within groups of
--    (session, driver, compound) (each variable minus its group mean, so car pace, driver
--    and compound drop out), solving the two-variable least squares directly:
--        b_fuel = (Saa*Sly - Sal*Say) / (Saa*Sll - Sal^2)
--    where S are sums of products of the de-meaned variables (a = age, l = lap, y = time).
--    Groups where the driver ran the compound twice provide the information.
--    Evidence (6 December 2026): b_fuel = -0.060 s/lap (2025), -0.044 s/lap (2026). Per
--    race, where age and lap separate (independent share >= 0.3) the estimates run about
--    -0.03 to -0.08 s/lap; one-stop races (Baku, Miami, Monza, Suzuka 2025) can't be
--    estimated and a few with little separation are wild (Spa 2025 -1.33), hence one
--    pooled value per season. A rule of thumb (about 0.03 s per kg, 1.5-1.8 kg per lap)
--    gives -0.05 to -0.06 s/lap with 2025's fuel loads; 2026 cars start with less fuel.
--    corrected lap = lap_duration - b_fuel * (lap_number - 1)   (the lap at full-tank weight)
--    slope_fuel_corrected = regr_slope(corrected lap, tyre_age_on_lap).
-- 3. within_stint_slope_fuel_corrected: the slope inside each stint (time and age minus the
--    stint's mean), minus b_fuel. Car-to-car pace differences drop out; a robustness check.
-- 4. Minimum sample: slopes are only given for groups with >= 100 laps from >= 10 stints
--    (meets_min_sample); otherwise they are null and the row only carries the counts.
--    Evidence: the slope's standard error by group size, median (max): < 20 laps 0.198 s/lap
--    (0.388); 20-49 0.031 (0.126); 50-99 0.027 (0.062); 100-199 0.019 (0.093); 200+ 0.006
--    (0.036). Degradation is typically 0.03-0.08 s/lap, so the error must be well under that:
--    from 100 laps the median error is under 0.02. Ten stints means several cars and
--    drivers, so one driver's stint can't decide the slope. 96 of 121 groups qualify.
--
-- Caveats
-- - b_fuel also contains track evolution (the track gets faster as rubber goes down), so
--   it is a race-progress effect, not fuel alone; one value per season, not per circuit.
-- - Selection: teams choose compounds and stint lengths for each track, so a compound
--   that degrades badly is run for short stints or not at all; slopes describe how tyres
--   were used, not a controlled test. Same for which cars ran which compound.
-- - Intermediates: the track dries during a stint, so slopes are often negative.
-- - Pooled r2 is low: differences in car pace dwarf tyre wear.

CREATE OR REPLACE TABLE mart_fuel_effect AS
WITH laps AS (
    SELECT l.session_key, l.year, l.driver_number, l.compound, l.lap_number,
           l.tyre_age_on_lap AS age, l.lap_duration AS y
    FROM fct_laps AS l
    WHERE l.session_type = 'Race' AND l.session_name = 'Race'
      AND l.is_clean_lap AND l.stint_reliable AND l.compound IS NOT NULL
),
demeaned AS (
    -- each variable minus its (session, driver, compound) mean
    SELECT session_key, year,
           y - avg(y) OVER g                   AS yc,
           age - avg(age) OVER g               AS ac,
           lap_number - avg(lap_number) OVER g AS lc
    FROM laps
    WINDOW g AS (PARTITION BY session_key, driver_number, compound)
),
season AS (
    SELECT year, count(*) AS laps,
           sum(ac * ac) AS saa, sum(lc * lc) AS sll, sum(ac * lc) AS sal,
           sum(ac * yc) AS say, sum(lc * yc) AS sly
    FROM demeaned GROUP BY year
),
per_race AS (
    -- the same fit per race, only to show the spread (not used in the correction)
    SELECT year, session_key,
           (sum(ac*ac) * sum(lc*lc) - sum(ac*lc)^2) / nullif(sum(ac*ac) * sum(lc*lc), 0) AS independent_share,
           (sum(ac*ac) * sum(lc*yc) - sum(ac*lc) * sum(ac*yc))
               / nullif(sum(ac*ac) * sum(lc*lc) - sum(ac*lc)^2, 0)                        AS b_fuel
    FROM demeaned GROUP BY year, session_key
)
SELECT
    s.year,
    (s.saa * s.sly - s.sal * s.say) / (s.saa * s.sll - s.sal * s.sal) AS fuel_s_per_lap,   -- b_fuel
    (s.sll * s.say - s.sal * s.sly) / (s.saa * s.sll - s.sal * s.sal) AS age_s_per_lap,    -- b_age, all compounds
    s.laps,
    (SELECT count(*) FROM per_race AS r WHERE r.year = s.year AND r.independent_share >= 0.3) AS races_identified,
    (SELECT median(r.b_fuel) FROM per_race AS r WHERE r.year = s.year AND r.independent_share >= 0.3) AS race_median_fuel_s_per_lap,
    (SELECT min(r.b_fuel) FROM per_race AS r WHERE r.year = s.year AND r.independent_share >= 0.3) AS race_min_fuel_s_per_lap,
    (SELECT max(r.b_fuel) FROM per_race AS r WHERE r.year = s.year AND r.independent_share >= 0.3) AS race_max_fuel_s_per_lap
FROM season AS s;

CREATE OR REPLACE TABLE mart_tyre_degradation AS
WITH laps AS (
    SELECT l.session_key, l.year, s.circuit_key, s.circuit_short_name, l.driver_number,
           l.stint_number, l.compound, l.lap_number, l.tyre_age_on_lap AS age, l.lap_duration AS y,
           l.lap_duration - f.fuel_s_per_lap * (l.lap_number - 1) AS y_fc,   -- fuel-corrected
           f.fuel_s_per_lap
    FROM fct_laps AS l
    JOIN dim_session AS s USING (session_key)
    JOIN mart_fuel_effect AS f ON f.year = l.year
    WHERE l.session_type = 'Race' AND l.session_name = 'Race'
      AND l.is_clean_lap AND l.stint_reliable AND l.compound IS NOT NULL
),
with_stint AS (
    SELECT *,
           y - avg(y) OVER st     AS y_in_stint,
           age - avg(age) OVER st AS age_in_stint
    FROM laps
    WINDOW st AS (PARTITION BY session_key, driver_number, stint_number)
),
groups AS (
    SELECT year, circuit_key, any_value(circuit_short_name) AS circuit_short_name, compound,
           count(*) AS laps,
           count(DISTINCT (session_key, driver_number, stint_number)) AS stints,
           count(DISTINCT driver_number) AS drivers,
           max(age) AS max_tyre_age,
           any_value(fuel_s_per_lap) AS fuel_s_per_lap,
           regr_slope(y, age)                    AS slope,
           regr_r2(y, age)                       AS r2,
           regr_slope(y_fc, age)                 AS slope_fc,
           regr_r2(y_fc, age)                    AS r2_fc,
           regr_slope(y_in_stint, age_in_stint) - any_value(fuel_s_per_lap) AS within_fc
    FROM with_stint
    GROUP BY year, circuit_key, compound
)
SELECT
    year, circuit_key, circuit_short_name, compound,
    laps, stints, drivers, max_tyre_age,
    laps >= 100 AND stints >= 10 AS meets_min_sample,          -- minimum sample (method 4)
    CASE WHEN laps >= 100 AND stints >= 10 THEN slope END     AS slope_s_per_lap,
    CASE WHEN laps >= 100 AND stints >= 10 THEN r2 END        AS r2,
    fuel_s_per_lap,
    CASE WHEN laps >= 100 AND stints >= 10 THEN slope_fc END  AS slope_fuel_corrected,
    CASE WHEN laps >= 100 AND stints >= 10 THEN r2_fc END     AS r2_fuel_corrected,
    CASE WHEN laps >= 100 AND stints >= 10 THEN within_fc END AS within_stint_slope_fuel_corrected
FROM groups
ORDER BY year, circuit_short_name, compound;
