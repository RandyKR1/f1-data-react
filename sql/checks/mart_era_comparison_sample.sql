-- severity: FAIL
-- description: mart_era_*: overtake counts add up; with --full-scope, every circuit-season has a pole time, a race-pace median from >= 100 clean top-10 laps, >= 15 starters, and an official lap count.
-- Evidence (6 Dec 2026): smallest pace sample 267 laps (Miami 2025), fewest starters 18.
SELECT circuit_short_name, year, 'missing or small sample' AS problem
FROM mart_era_circuit_season
WHERE coalesce(getvariable('full_scope'), true)     -- completeness: skipped on partial data
  AND (pole_time IS NULL OR official_laps IS NULL OR coalesce(clean_laps_top10, 0) < 100 OR coalesce(starters, 0) < 15)
UNION ALL
SELECT circuit_short_name, year, 'overtake counts do not add up'
FROM mart_era_circuit_season
WHERE overtakes_all <> overtakes_on_track + removed_not_racing + removed_neutralized + removed_pit_lap;
