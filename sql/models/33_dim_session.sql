-- dim_session: one row per session, with its local date and time
--
-- Grain:       one row per session
-- Natural key: session_key
-- Built from:  stg_sessions, stg_laps
--
-- date_start / date_end are UTC (TIMESTAMPTZ). local_start is the session's
-- start on the local clock (UTC + gmt_offset, as a plain TIMESTAMP), and
-- local_date its date: the date formula1.com shows. They differ from the UTC
-- date for evening races in the Americas (Las Vegas: Saturday night locally
-- is Sunday in UTC). is_sprint marks 'Sprint' and 'Sprint Qualifying', which
-- OpenF1 files under session_type 'Race' / 'Qualifying'.

CREATE OR REPLACE TABLE dim_session AS
SELECT
    s.session_key,
    s.meeting_key,
    s.year,
    s.session_name,
    s.session_type,
    s.session_name IN ('Sprint', 'Sprint Qualifying')        AS is_sprint,
    s.circuit_key,
    s.circuit_short_name,
    s.location,
    s.country_key,
    s.country_code,
    s.country_name,
    s.date_start,
    s.date_end,
    s.gmt_offset,
    timezone('UTC', s.date_start) + s.gmt_offset              AS local_start,
    CAST(timezone('UTC', s.date_start) + s.gmt_offset AS DATE) AS local_date,
    s.is_cancelled,
    s.session_key IN (SELECT session_key FROM stg_laps)       AS has_lap_data
FROM stg_sessions AS s
ORDER BY s.date_start;
