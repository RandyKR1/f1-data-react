-- severity: WARN
-- description: fct_laps: each session's share of clean laps is plausible (Race 0.50-0.97, Qualifying 0.20-0.50).
-- A share outside the range suggests a flag stopped working (too few or too many laps
-- excluded) rather than an impossible value, so this only warns.
-- Evidence (29 Nov 2026), per-session share of is_clean_lap:
--   Race (45):       0.583-0.934, median 0.834. Lowest are wet or heavily neutralized races:
--                    Silverstone 2025 0.583 (31% neutralized), Melbourne 2025 0.597 (37%),
--                    Kuala Lumpur 2026 0.644 (28%).
--   Qualifying (44): 0.249-0.461, median 0.305. Lowest Austin 2025 0.249; highest
--                    Las Vegas 2025 0.461 (long runs of flying laps).
-- The ranges leave room around what has been seen: below 0.50 a race would have to be
-- more than half neutralized; above 0.97 almost nothing would be excluded.
WITH shares AS (
    SELECT session_key, session_type, count(*) AS laps, avg(CAST(is_clean_lap AS INTEGER)) AS clean_share
    FROM fct_laps GROUP BY session_key, session_type
)
SELECT session_key, session_type, laps, round(clean_share, 3) AS clean_share
FROM shares
WHERE (session_type = 'Race' AND clean_share NOT BETWEEN 0.50 AND 0.97)
   OR (session_type = 'Qualifying' AND clean_share NOT BETWEEN 0.20 AND 0.50);
