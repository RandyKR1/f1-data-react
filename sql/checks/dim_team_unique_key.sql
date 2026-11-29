-- severity: FAIL
-- description: dim_team: team_key is unique, and so is (year, team_name).
SELECT team_key, count(*) AS n FROM dim_team GROUP BY team_key HAVING count(*) > 1
UNION ALL
SELECT year || ' ' || team_name, count(*) FROM dim_team GROUP BY year, team_name HAVING count(*) > 1;
