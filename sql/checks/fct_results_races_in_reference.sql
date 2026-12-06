-- severity: WARN
-- description: fct_results: races present but not yet in docs/reference/official_race_results.csv (add them to the reference file).
-- A new race (e.g. Lusail, Abu Dhabi) is ingested before anyone adds its official result
-- to the reference, so this only warns.
WITH official AS (
    SELECT CAST(date AS DATE) AS local_date
    FROM read_csv('docs/reference/official_race_results.csv', header = true)
)
SELECT f.session_key, s.local_date, s.location
FROM fct_results AS f
JOIN dim_session AS s ON s.session_key = f.session_key
WHERE f.session_name = 'Race' AND f.position = 1
  AND s.local_date NOT IN (SELECT local_date FROM official);
