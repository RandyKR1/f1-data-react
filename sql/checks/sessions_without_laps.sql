-- severity: FAIL
-- description: every ingested session (one with a driver list) has laps in fct_laps.
-- Sessions not ingested yet (e.g. this weekend's) or cancelled have no driver list either, so
-- they aren't counted here. Evidence (29 Nov 2026): 89 of 90 ingested sessions have laps; the
-- one without is Baku 2025 Qualifying (9900), where OpenF1 has no laps data. It is listed in
-- docs/reference/check_exceptions.csv with the reason; the check itself stays strict.
SELECT s.session_key, s.session_name, s.location, s.year
FROM dim_session AS s
WHERE EXISTS (SELECT 1 FROM stg_drivers AS d WHERE d.session_key = s.session_key)
  AND NOT EXISTS (SELECT 1 FROM fct_laps AS l WHERE l.session_key = s.session_key);
