-- dim_team: one row per team per season
--
-- Grain:       one row per team per season
-- Natural key: team_key = '<year>_<slug(team_name)>', e.g. '2026_red_bull_racing'
-- Built from:  stg_drivers, stg_sessions
--
-- Teams are per season because names change between seasons (Kick Sauber in
-- 2025 became Audi in 2026; Cadillac joined in 2026), and there's no lineage
-- id in OpenF1. team_colour: OpenF1 changed every team's colour value partway
-- through 2025 (each 2025 team has two), so this is the most common value in
-- the season; team_colours lists them all.

CREATE OR REPLACE TABLE dim_team AS
SELECT
    s.year || '_' || slug(d.team_name)              AS team_key,
    s.year,
    d.team_name,
    mode(d.team_colour)                             AS team_colour,
    list(DISTINCT d.team_colour)                    AS team_colours,
    count(DISTINCT slug(d.first_name || ' ' || d.last_name)) AS drivers
FROM stg_drivers AS d
JOIN stg_sessions AS s USING (session_key)
WHERE d.team_name IS NOT NULL
GROUP BY s.year, d.team_name
ORDER BY s.year, d.team_name;
