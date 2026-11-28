-- dim_season: year is unique. Returns violating rows (none = pass).
SELECT year, count(*) AS n FROM dim_season GROUP BY year HAVING count(*) > 1;
