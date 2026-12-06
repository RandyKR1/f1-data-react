-- severity: FAIL
-- description: marts: every mart table's key is unique and never null.
SELECT 'mart_fuel_effect' AS tbl, CAST(year AS VARCHAR) AS k, count(*) AS n FROM mart_fuel_effect GROUP BY ALL HAVING count(*) > 1 OR k IS NULL
UNION ALL
SELECT 'mart_tyre_degradation', year || '|' || circuit_key || '|' || compound, count(*) FROM mart_tyre_degradation GROUP BY ALL HAVING count(*) > 1 OR year || '|' || circuit_key || '|' || compound IS NULL
UNION ALL
SELECT 'mart_teammate_gaps_by_session', session_key || '|' || driver_key, count(*) FROM mart_teammate_gaps_by_session GROUP BY ALL HAVING count(*) > 1 OR session_key || '|' || driver_key IS NULL
UNION ALL
SELECT 'mart_teammate_gaps', year || '|' || team_key || '|' || driver_key || '|' || teammate_key, count(*) FROM mart_teammate_gaps GROUP BY ALL HAVING count(*) > 1 OR year || '|' || team_key || '|' || driver_key || '|' || teammate_key IS NULL
UNION ALL
SELECT 'mart_era_circuit_season', circuit_key || '|' || year, count(*) FROM mart_era_circuit_season GROUP BY ALL HAVING count(*) > 1 OR circuit_key || '|' || year IS NULL
UNION ALL
SELECT 'mart_era_comparison', circuit_key || '|' || year_a || '|' || year_b, count(*) FROM mart_era_comparison GROUP BY ALL HAVING count(*) > 1 OR circuit_key || '|' || year_a || '|' || year_b IS NULL;
