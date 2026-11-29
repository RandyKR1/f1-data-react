-- severity: FAIL
-- description: dim_circuit: circuit_key is unique.
SELECT circuit_key, count(*) AS n FROM dim_circuit GROUP BY circuit_key HAVING count(*) > 1;
