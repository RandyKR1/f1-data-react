-- severity: FAIL
-- description: every session present (one with a driver list) has laps; with --full-scope, so does every finished Race and Qualifying session up to the latest one with data.
-- Present sessions: evidence (29 Nov 2026), 89 of 90 have laps; the one without is Baku 2025
-- Qualifying (9900), where OpenF1 has no laps data. It is listed in
-- docs/reference/check_exceptions.csv with the reason; the check itself stays strict.
-- Full scope (completeness): a finished, non-cancelled Race or Qualifying session of a season
-- with data, ending no later than the latest session with data, that has no laps at all
-- (e.g. one that was never downloaded). Sessions after the latest one with data (this
-- weekend's, not ingested yet) aren't counted. Evidence (6 Dec 2026): none besides Baku.
WITH present AS (
    SELECT DISTINCT session_key FROM stg_drivers
),
latest AS (
    SELECT max(s.date_end) AS date_end, min(s.year) AS first_year
    FROM dim_session AS s WHERE s.session_key IN (SELECT session_key FROM present)
)
SELECT s.session_key, s.session_name, s.location, s.year,
       CASE WHEN s.session_key IN (SELECT session_key FROM present) THEN 'present, no laps'
            ELSE 'missing (full scope)' END AS problem
FROM dim_session AS s, latest
WHERE NOT EXISTS (SELECT 1 FROM fct_laps AS l WHERE l.session_key = s.session_key)
  AND (s.session_key IN (SELECT session_key FROM present)
       OR (coalesce(getvariable('full_scope'), true)
           AND s.session_name IN ('Race', 'Qualifying')
           AND NOT coalesce(s.is_cancelled, false)
           AND s.year >= latest.first_year
           AND s.date_end <= latest.date_end));
