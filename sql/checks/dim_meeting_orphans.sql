-- severity: FAIL
-- description: dim_meeting: every meeting's circuit is in dim_circuit and its year in dim_season.
SELECT m.meeting_key, m.circuit_key, m.year FROM dim_meeting AS m
WHERE m.circuit_key NOT IN (SELECT circuit_key FROM dim_circuit)
   OR m.year NOT IN (SELECT year FROM dim_season);
