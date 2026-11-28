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

CREATE OR REPLACE TABLE dim_entry AS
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
ORDER BY q.meeting_key, d.driver_number;
