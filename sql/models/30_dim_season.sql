-- dim_season: one row per season in the schedule
--
-- Grain:       one row per year
-- Natural key: year
-- Built from:  stg_meetings, stg_sessions
--
-- regulation_era: F1's technical regulations change in eras. 2022-2025 is one
-- era (ground-effect cars, introduced in 2022); 2026 brought new chassis and
-- power-unit rules, so 2026 onward is the next era. Our data starts in 2023,
-- so it holds the last three seasons of the 2022 era and the first of 2026.
-- Comparing pace across the boundary (e.g. 2025 vs 2026 lap times) mixes
-- different cars; use the era to keep comparisons within one.

CREATE OR REPLACE TABLE dim_season AS
SELECT
    m.year,
    CASE WHEN m.year BETWEEN 2022 AND 2025 THEN '2022-2025'
         WHEN m.year >= 2026               THEN '2026+'
    END                                                       AS regulation_era,
    count(*) FILTER (WHERE NOT m.is_cancelled
                       AND m.meeting_name NOT ILIKE '%testing%') AS grands_prix,
    count(*) FILTER (WHERE m.is_cancelled)                    AS cancelled_meetings,
    count(*) FILTER (WHERE m.meeting_name ILIKE '%testing%')  AS testing_meetings
FROM stg_meetings AS m
GROUP BY m.year
ORDER BY m.year;
