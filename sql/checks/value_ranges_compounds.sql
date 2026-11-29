-- severity: FAIL
-- description: tyre compounds are in the known set (SOFT, MEDIUM, HARD, INTERMEDIATE, WET) or null; compound_raw may also be 'UNKNOWN'.
-- Evidence (29 Nov 2026): stints_clean has only the five compounds, 2 'UNKNOWN' (compound
-- null) and 8 null; fct_laps has the five plus 36 null laps.
WITH vals AS (
    SELECT 'stints_clean.compound' AS col, session_key, driver_number, compound AS value FROM stints_clean
    UNION ALL SELECT 'fct_stints.compound', session_key, driver_number, compound FROM fct_stints
    UNION ALL SELECT 'fct_laps.compound', session_key, driver_number, compound FROM fct_laps
)
SELECT col, session_key, driver_number, value, count(*) AS n_rows FROM vals
WHERE value NOT IN ('SOFT', 'MEDIUM', 'HARD', 'INTERMEDIATE', 'WET')
GROUP BY ALL
UNION ALL
SELECT 'stints_clean.compound_raw', session_key, driver_number, compound_raw, count(*) FROM stints_clean
WHERE compound_raw NOT IN ('SOFT', 'MEDIUM', 'HARD', 'INTERMEDIATE', 'WET', 'UNKNOWN')
GROUP BY ALL;
