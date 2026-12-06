-- severity: FAIL
-- description: mart_tyre_degradation: slopes only where the sample is >= 100 laps from >= 10 stints, and always there; with --full-scope, the fuel effect rests on >= 5,000 laps and >= 5 identifiable races per season.
-- Thresholds and their evidence are in sql/marts/50_mart_tyre_degradation.sql (method 4).
-- Fuel (6 Dec 2026): 21,745 laps / 11 races (2025), 19,706 / 14 (2026).
SELECT 'slope without minimum sample' AS problem, year, circuit_short_name AS what, laps, stints
FROM mart_tyre_degradation
WHERE (laps < 100 OR stints < 10) AND (slope_s_per_lap IS NOT NULL OR slope_fuel_corrected IS NOT NULL
                                       OR within_stint_slope_fuel_corrected IS NOT NULL OR meets_min_sample)
UNION ALL
SELECT 'minimum sample but no slope', year, circuit_short_name, laps, stints
FROM mart_tyre_degradation
WHERE laps >= 100 AND stints >= 10 AND (slope_fuel_corrected IS NULL OR NOT meets_min_sample)
UNION ALL
SELECT 'fuel effect on too little data', year, 'fuel', laps, races_identified
FROM mart_fuel_effect
WHERE coalesce(getvariable('full_scope'), true)     -- needs a full season; skipped on partial data
  AND (laps < 5000 OR races_identified < 5 OR fuel_s_per_lap IS NULL);
