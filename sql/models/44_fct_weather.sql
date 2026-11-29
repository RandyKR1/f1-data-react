-- fct_weather: track-side weather readings (about one a minute)
--
-- Grain:       one row per weather reading per session
-- Natural key: (session_key, date)
-- Built from:  stg_weather (no cleaning needed: key unique, no stray rows)
-- Keys:        session_key -> dim_session, meeting_key -> dim_meeting.
--              Weather is session-level, so no driver or team keys.

CREATE OR REPLACE TABLE fct_weather AS
SELECT
    w.session_key,
    w.meeting_key,
    s.session_name,
    w.date,
    w.air_temperature,
    w.track_temperature,
    w.humidity,
    w.pressure,
    w.wind_speed,
    w.wind_direction,
    w.rainfall,
    w.source_row,               -- position in the source file (API order)
    w.source_file               -- its Parquet schema holds the API's field order (the app export uses it)
FROM stg_weather AS w
JOIN dim_session AS s USING (session_key);
