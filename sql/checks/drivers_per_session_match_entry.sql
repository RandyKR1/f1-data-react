-- severity: FAIL
-- description: every Race and Qualifying driver list matches the weekend's entry list (dim_entry), both ways.
-- dim_entry comes from the Qualifying list, so for Qualifying this confirms the build; for
-- the Race it finds drivers who appear or disappear between the two.
-- Evidence (29 Nov 2026, 45 weekends): all Qualifying lists match; 44 of 45 Race lists
-- match; Barcelona 2025 Race lacks Stroll (#18), who withdrew after qualifying. That one is
-- in docs/reference/check_exceptions.csv with its reason, so build.py reports it as excepted
-- rather than this check ignoring it.
WITH sessions AS (
    SELECT s.session_key, s.meeting_key, s.session_name
    FROM dim_session AS s
    WHERE s.session_name IN ('Race', 'Qualifying')
      AND EXISTS (SELECT 1 FROM stg_drivers AS d WHERE d.session_key = s.session_key)
)
SELECT s.session_key, s.session_name, e.driver_number, e.driver_key, 'in entry list, not in session' AS problem
FROM sessions AS s
JOIN dim_entry AS e USING (meeting_key)
WHERE NOT EXISTS (SELECT 1 FROM stg_drivers AS d
                  WHERE d.session_key = s.session_key AND d.driver_number = e.driver_number)
UNION ALL
SELECT s.session_key, s.session_name, d.driver_number, d.name_acronym, 'in session, not in entry list'
FROM sessions AS s
JOIN stg_drivers AS d USING (session_key)
WHERE NOT EXISTS (SELECT 1 FROM dim_entry AS e
                  WHERE e.meeting_key = s.meeting_key AND e.driver_number = d.driver_number);
