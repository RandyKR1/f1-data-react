-- fct_stints: tyre stints, linked to the dimensions
--
-- Grain:       one row per driver per stint per session
-- Natural key: (session_key, driver_number, stint_number); driver_key can
--              replace driver_number (one driver per number per session)
-- Built from:  stints_clean (stray and zero-length stints already removed,
--              DNF last stints extended), dim_session, dim_entry
-- Keys:        session_key -> dim_session, meeting_key -> dim_meeting,
--              driver_key -> dim_driver, team_key -> dim_team (the team that
--              weekend, from dim_entry on meeting_key + driver_number)
--
-- laps_in_stint = lap_end - lap_start + 1; null for a backwards stint
-- (Melbourne 2025 #30 stint 3), whose range means nothing.
-- tyre_age_at_end = tyre_age_at_start + laps_in_stint - 1 (laps on the set
-- at the stint's last lap). stint_reliable / lap_end_inferred come from
-- stints_clean: filter on stint_reliable before trusting compound or age.

CREATE OR REPLACE TABLE fct_stints AS
SELECT
    st.session_key,
    st.meeting_key,
    s.session_name,
    st.driver_number,
    e.driver_key,
    e.team_key,
    st.stint_number,
    st.lap_start,
    st.lap_end,
    CASE WHEN st.lap_end >= st.lap_start THEN st.lap_end - st.lap_start + 1 END AS laps_in_stint,
    st.compound,
    st.tyre_age_at_start,
    CASE WHEN st.lap_end >= st.lap_start
         THEN st.tyre_age_at_start + st.lap_end - st.lap_start END            AS tyre_age_at_end,
    st.stint_reliable,
    st.lap_end_inferred,
    st.lap_end_raw,
    st.compound_raw
FROM stints_clean AS st
JOIN dim_session AS s USING (session_key)
LEFT JOIN dim_entry AS e
  ON e.meeting_key = st.meeting_key AND e.driver_number = st.driver_number;
