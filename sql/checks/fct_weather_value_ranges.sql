-- severity: FAIL
-- description: fct_weather: every reading is within its plausible range or null (air 0-50 °C, track 5-75 °C, humidity 0-100 %, pressure 700-1100 hPa, wind 0-30 m/s and 0-360°).
-- The ranges and their evidence are in sql/models/44_fct_weather.sql.
SELECT session_key, date, air_temperature, track_temperature, humidity, pressure, wind_speed, wind_direction
FROM fct_weather
WHERE air_temperature   NOT BETWEEN 0 AND 50
   OR track_temperature NOT BETWEEN 5 AND 75
   OR humidity          NOT BETWEEN 0 AND 100
   OR pressure          NOT BETWEEN 700 AND 1100
   OR wind_speed        NOT BETWEEN 0 AND 30
   OR wind_direction    NOT BETWEEN 0 AND 360;
