-- dim_circuit: one row per circuit, with every name it has appeared under
--
-- Grain:       one row per circuit
-- Natural key: circuit_key
-- Built from:  stg_meetings
--
-- OpenF1's `location` and meeting names change between seasons for the same
-- circuit (Monaco / Monte Carlo, Sakhir / Bahrain, Yas Island / Yas Marina,
-- Miami / Miami Gardens; see docs/data_quirks.md), and a meeting name can
-- move to another circuit (the 2026 "Bahrain Grand Prix" in Kuala Lumpur).
-- Group and compare venues by circuit_key; the lists here show every name.
-- circuit_short_name is the same in every meeting of a circuit (checked).

CREATE OR REPLACE TABLE dim_circuit AS
SELECT
    circuit_key,
    any_value(circuit_short_name)                             AS circuit_short_name,
    arg_max(circuit_type, date_start)                         AS circuit_type,
    arg_max(country_name, date_start)                         AS country_name,
    list(DISTINCT location ORDER BY location)                 AS locations,
    list(DISTINCT meeting_name ORDER BY meeting_name)         AS meeting_names,
    min(year)                                                 AS first_year,
    max(year)                                                 AS last_year,
    count(*)                                                  AS meetings
FROM stg_meetings
GROUP BY circuit_key
ORDER BY circuit_key;
