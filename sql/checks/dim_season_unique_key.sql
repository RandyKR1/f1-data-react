-- severity: FAIL
-- description: dim_season: year is unique.
SELECT year, count(*) AS n FROM dim_season GROUP BY year HAVING count(*) > 1;
