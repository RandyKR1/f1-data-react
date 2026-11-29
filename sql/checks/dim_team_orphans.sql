-- severity: FAIL
-- description: dim_team: every team's season is in dim_season.
SELECT team_key, year FROM dim_team WHERE year NOT IN (SELECT year FROM dim_season);
