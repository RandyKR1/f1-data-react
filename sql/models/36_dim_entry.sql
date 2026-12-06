-- dim_entry: who drove for which team at each weekend
--
-- Grain:       one row per driver per meeting (weekend)
-- Natural key: (meeting_key, driver_key); (meeting_key, driver_number) is
--              unique too
-- Built from:  stg_drivers of the meeting's 'Qualifying' session, stg_sessions
--
-- Taken from the Qualifying session's driver list, not the race's, so a
-- driver who qualified but is missing from the race files still appears:
-- Stroll at Barcelona 2025 is in the Qualifying list but not in the race's
-- drivers or results (he withdrew after qualifying). No race driver is
-- missing from its Qualifying list. Only weekends with Qualifying driver data
-- have entries (45 so far). team_key carries the driver's team that weekend,
-- which matters for mid-season moves: Lawson and Tsunoda swapped seats from
-- round 3 of 2025; in 2026 Lawson drove for Red Bull Racing in rounds 12-14
-- (with Tsunoda in his Racing Bulls seat) and returned to Racing Bulls from
-- round 15. Stand-ins also appear (Haas 2026: Hirakawa round 19, Câmara
-- rounds 20-21).
--
-- Fallback: a weekend whose Qualifying driver list isn't in the database takes
-- its entries from the Race's driver list (qualifying_session_key null). This
-- happens on a partial database, e.g. the scheduled job's fresh machine
-- ingesting a race after its qualifying session was already exported.
-- Evidence (6 December 2026): all 941 race-list drivers are in their weekend's
-- Qualifying list with the same name and team; the only qualifier missing from
-- a race list is Stroll, Barcelona 2025 (withdrew). So the race list loses only
-- withdrawn qualifiers. On the full data no weekend uses the fallback (0 rows).

CREATE OR REPLACE TABLE dim_entry AS
WITH qualifying_entries AS (
    SELECT
        q.meeting_key,
        slug(d.first_name || ' ' || d.last_name)        AS driver_key,
        q.year,
        d.driver_number,
        d.name_acronym,
        q.year || '_' || slug(d.team_name)              AS team_key,
        d.team_name,
        q.session_key                                   AS qualifying_session_key,
        r.session_key                                   AS race_session_key,
        EXISTS (SELECT 1 FROM stg_drivers AS x
                WHERE x.session_key = r.session_key
                  AND x.driver_number = d.driver_number) AS in_race_driver_list
    FROM stg_sessions AS q
    JOIN stg_drivers AS d ON d.session_key = q.session_key
    LEFT JOIN stg_sessions AS r
      ON r.meeting_key = q.meeting_key AND r.session_name = 'Race'
    WHERE q.session_name = 'Qualifying'
),
race_fallback AS (
    -- Weekends with no Qualifying driver list: entries from the Race's list
    SELECT
        r.meeting_key,
        slug(d.first_name || ' ' || d.last_name)        AS driver_key,
        r.year,
        d.driver_number,
        d.name_acronym,
        r.year || '_' || slug(d.team_name)              AS team_key,
        d.team_name,
        CAST(NULL AS BIGINT)                            AS qualifying_session_key,
        r.session_key                                   AS race_session_key,
        true                                            AS in_race_driver_list
    FROM stg_sessions AS r
    JOIN stg_drivers AS d ON d.session_key = r.session_key
    WHERE r.session_name = 'Race'
      AND r.meeting_key NOT IN (SELECT meeting_key FROM qualifying_entries)
)
SELECT * FROM qualifying_entries
UNION ALL
SELECT * FROM race_fallback
ORDER BY meeting_key, driver_number;
