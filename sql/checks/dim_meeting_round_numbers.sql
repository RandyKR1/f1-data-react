-- severity: FAIL
-- description: dim_meeting: Grand Prix round numbers run 1..n without gaps or repeats in each season.
SELECT year, count(round_number) AS rounds, max(round_number) AS max_round, count(DISTINCT round_number) AS distinct_rounds
FROM dim_meeting WHERE round_number IS NOT NULL GROUP BY year
HAVING max(round_number) <> count(round_number) OR count(DISTINCT round_number) <> count(round_number);
