-- severity: FAIL
-- description: dim_season: every season has a regulation era.
SELECT year FROM dim_season WHERE regulation_era IS NULL;
