-- dim_meeting: one row per meeting (Grand Prix weekend or testing event)
--
-- Grain:       one row per meeting
-- Natural key: meeting_key
-- Built from:  stg_meetings
--
-- round_number: the championship round, counting Grands Prix in date order
-- within the season; null for testing (meeting_name contains "Testing") and
-- cancelled meetings. date_start / date_end stay in UTC; local dates are in
-- dim_session.

CREATE OR REPLACE TABLE dim_meeting AS
SELECT
    meeting_key,
    year,
    meeting_name,
    meeting_official_name,
    circuit_key,
    circuit_short_name,
    circuit_type,
    circuit_info_url,
    circuit_image,
    location,
    country_key,
    country_name,
    country_code,
    country_flag,
    date_start,
    date_end,
    gmt_offset,
    is_cancelled,
    meeting_name ILIKE '%testing%' AS is_testing,
    CASE WHEN NOT is_cancelled AND meeting_name NOT ILIKE '%testing%'
         THEN row_number() OVER (
                  PARTITION BY year,
                               (NOT is_cancelled AND meeting_name NOT ILIKE '%testing%')
                  ORDER BY date_start)
    END AS round_number
FROM stg_meetings
ORDER BY date_start;
