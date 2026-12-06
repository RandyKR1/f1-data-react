-- dim_driver: one row per driver (person), across seasons
--
-- Grain:       one row per driver
-- Natural key: driver_key = slug(first_name || ' ' || last_name), e.g.
--              'lando_norris', 'rafael_camara'
-- Built from:  stg_drivers, stg_sessions
--
-- Why this key (checked on all 1,883 driver rows, 2025-2026, 27 Nov 2026):
--   - driver_number isn't stable across seasons: Norris is #4 in 2025 and #1
--     in 2026, Verstappen #1 in 2025 and #3 in 2026. Within a season
--     (year, driver_number) always means one person.
--   - Names vary only in accents: #51 in 2026 is 'Rafael Câmara' at São Paulo
--     and 'Rafael Camara' at Las Vegas. The slug strips accents, so both are
--     one driver. No two people share a name otherwise.
--   - name_acronym is stable per person here, but the FIA reuses codes across
--     eras (MSC: Michael and Mick Schumacher), so it isn't used as the key.
-- Display names: the accented spelling where both occur (strip_accents(x) <> x
-- sorts first), else the most recent.

CREATE OR REPLACE TABLE dim_driver AS
WITH rows AS (
    SELECT d.*, s.year, s.date_start,
           slug(d.first_name || ' ' || d.last_name) AS driver_key,
           (d.first_name || d.last_name) <> strip_accents(d.first_name || d.last_name) AS has_accents
    FROM stg_drivers AS d
    JOIN stg_sessions AS s USING (session_key)
),
numbers AS (
    SELECT driver_key, list(struct_pack(year := year, driver_number := driver_number)
                            ORDER BY year) AS numbers_by_year
    FROM (SELECT DISTINCT driver_key, year, driver_number FROM rows)
    GROUP BY driver_key
)
SELECT
    r.driver_key,
    arg_max(r.first_name, (r.has_accents, r.date_start))    AS first_name,
    arg_max(r.last_name,  (r.has_accents, r.date_start))    AS last_name,
    arg_max(r.full_name,  (r.has_accents, r.date_start))    AS full_name,
    mode(r.name_acronym)                                    AS name_acronym,
    any_value(n.numbers_by_year)                            AS numbers_by_year,
    arg_max(r.headshot_url, r.date_start)                   AS headshot_url,
    min(r.year)                                             AS first_year,
    max(r.year)                                             AS last_year,
    count(DISTINCT r.session_key)                           AS sessions
FROM rows AS r
JOIN numbers AS n USING (driver_key)
GROUP BY r.driver_key
ORDER BY r.driver_key;
