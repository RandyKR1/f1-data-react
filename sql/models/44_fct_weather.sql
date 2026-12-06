-- fct_weather: track-side weather readings (about one a minute)
--
-- Grain:       one row per weather reading per session
-- Natural key: (session_key, date)
-- Built from:  stg_weather (11,133 rows; key unique, no stray rows; every row kept)
-- Keys:        session_key -> dim_session, meeting_key -> dim_meeting.
--              Weather is session-level, so no driver or team keys.
--
-- Rule: a value outside its plausible range is set to NULL (the reading's other values are
-- kept); out_of_range_fields lists which, and track_temperature_raw keeps the value as sent.
-- Ranges are wider than anything real seen so far and include every physical extreme of the
-- calendar (Mexico City's altitude, Las Vegas nights):
--   air_temperature    0-50 °C     seen 11.6-35.1
--   track_temperature  5-75 °C     seen 12.0-59.0, plus 14 readings of exactly 0.0
--   humidity           0-100 %     seen 12.0-94.3
--   pressure           700-1100 hPa seen 780.3 (Mexico City) - 1028.9
--   wind_speed         0-30 m/s    seen 0.0-6.9
--   wind_direction     0-360 °     seen 0-360
-- Evidence (6 December 2026): the only values out of range are 14 track temperatures of
-- exactly 0.0 °C, all in 2026 sessions (Baku, Kuala Lumpur and Mexico City races 2 each;
-- one each in Marina Bay Q and race, Las Vegas Q and race, São Paulo Q and race, Austin
-- race, Kuala Lumpur Q). Each is a single reading between neighbours of 14-59 °C, with air
-- at 12-33 °C; outside these, track temperature is never below 12.0 °C and always at least
-- 0.2 °C above air temperature. So they are sensor glitches, not weather.
-- Other jumps between neighbouring readings (e.g. São Paulo 2026, 20-40 °C as cloud comes
-- and goes) are non-zero and plausible, and are kept.

CREATE OR REPLACE TABLE fct_weather AS
WITH checked AS (
    SELECT w.*,
           list_filter([
               CASE WHEN w.air_temperature   NOT BETWEEN 0 AND 50     THEN 'air_temperature' END,
               CASE WHEN w.track_temperature NOT BETWEEN 5 AND 75     THEN 'track_temperature' END,
               CASE WHEN w.humidity          NOT BETWEEN 0 AND 100    THEN 'humidity' END,
               CASE WHEN w.pressure          NOT BETWEEN 700 AND 1100 THEN 'pressure' END,
               CASE WHEN w.wind_speed        NOT BETWEEN 0 AND 30     THEN 'wind_speed' END,
               CASE WHEN w.wind_direction    NOT BETWEEN 0 AND 360    THEN 'wind_direction' END
           ], x -> x IS NOT NULL) AS out_of_range_fields
    FROM stg_weather AS w
)
SELECT
    w.session_key,
    w.meeting_key,
    s.session_name,
    w.date,
    CASE WHEN NOT list_contains(w.out_of_range_fields, 'air_temperature')   THEN w.air_temperature END   AS air_temperature,
    CASE WHEN NOT list_contains(w.out_of_range_fields, 'track_temperature') THEN w.track_temperature END AS track_temperature,
    CASE WHEN NOT list_contains(w.out_of_range_fields, 'humidity')          THEN w.humidity END          AS humidity,
    CASE WHEN NOT list_contains(w.out_of_range_fields, 'pressure')          THEN w.pressure END          AS pressure,
    CASE WHEN NOT list_contains(w.out_of_range_fields, 'wind_speed')        THEN w.wind_speed END        AS wind_speed,
    CASE WHEN NOT list_contains(w.out_of_range_fields, 'wind_direction')    THEN w.wind_direction END    AS wind_direction,
    w.rainfall,
    w.out_of_range_fields,      -- the fields set to NULL by the range rule (empty list = none)
    w.track_temperature         AS track_temperature_raw,   -- as OpenF1 sent it
    w.source_row,               -- position in the source file (API order)
    w.source_file               -- its Parquet schema holds the API's field order (the app export uses it)
FROM checked AS w
JOIN dim_session AS s USING (session_key);
