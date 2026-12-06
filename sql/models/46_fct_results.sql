-- fct_results: the complete result of every entered driver in every session
--
-- Grain:       one row per entered driver per session (Race and Qualifying)
-- Natural key: (session_key, driver_key)
-- Built from:  dim_entry (who was entered that weekend), dim_session,
--              stg_session_result (left-joined: a driver without a result row
--              still gets a row), fct_starting_grid
-- Keys:        session_key -> dim_session, meeting_key -> dim_meeting,
--              driver_key -> dim_driver, team_key -> dim_team
--
-- Coverage (29 November 2026): 942 entries x 2 sessions = 1,884 rows;
-- stg_session_result has 1,877. The 7 entries with no result row get
-- result_status 'Missing from results': Stroll, Barcelona 2025 Race (withdrew
-- after qualifying), and 6 qualifying entries that set no flying lap (0-2 laps
-- run) yet appear on the starting grid: Bortoleto São Paulo 2025; Verstappen,
-- Stroll and Sainz Melbourne 2026; Stroll and Bearman Madrid 2026. No result
-- row lacks an entry.
--
-- result_status, first match wins (evidence: every combination of position,
-- text code, flags, laps behind and Q times in stg_session_result):
--   no result row                          'Missing from results'           7
--   a text code in position (position_status) the code, e.g. 'RT'          1
--   dsq                                    'DSQ'                             6
--   dns                                    'DNS'                     13 race + 1 Q
--   Race:
--     dnf, no position                     'DNF'                           118
--     dnf, with a position                 'DNF, classified'                15
--                                          (completed enough of the race)
--     position, laps_behind                'Lapped +N'                     216
--     position                             'Finished'                      571
--     no position, laps_behind             'Not classified'                  2
--                                          (running at the end but too far
--                                          behind: Stroll +15 Melbourne 2026,
--                                          Albon +11 Barcelona 2026)
--   Qualifying:
--     position, dnf                        'DNF, classified'                11
--                                          (time set before stopping)
--     position                             'Classified'                    914
--     dnf, no position                     'DNF'                             3
--     no position, a Q time, no flags      'Excluded'                        5
--                                          (times thrown out: Albon and Sainz
--                                          Marina Bay 2025, Hadjar Miami 2026,
--                                          Lawson Mexico City 2026, Bearman Las
--                                          Vegas 2026)
--     no position, no time, no flags       'No time'                         1
--                                          (Ocon, Baku 2025)
--
-- Points: as in session_result (races). They follow the standard system
-- exactly: 25-18-15-12-10-8-6-4-2-1 for P1-P10 in all 45 races, 0 for
-- everyone else; no fastest-lap point (abolished for 2025). Null for
-- qualifying and for drivers with no result row.
-- grid_position / positions_gained (races): from fct_starting_grid;
-- positions_gained = grid_position - position (positive = places gained).

CREATE OR REPLACE TABLE fct_results AS
WITH entered AS (
    -- Every entered driver in the weekend's Race and Qualifying, for the sessions
    -- present in the database (with a driver list). On the full data that is every
    -- one (942 entries x 2); on a partial database (e.g. a race without its
    -- qualifying) it avoids rows for a session that isn't there.
    SELECT e.*, s.session_key, s.session_name, s.session_type
    FROM dim_entry AS e
    JOIN dim_session AS s
      ON s.meeting_key = e.meeting_key AND s.session_name IN ('Race', 'Qualifying')
    WHERE EXISTS (SELECT 1 FROM stg_drivers AS d WHERE d.session_key = s.session_key)
)
SELECT
    en.session_key,
    en.meeting_key,
    en.session_name,
    en.driver_key,
    en.team_key,
    en.driver_number,
    r.position,
    r.position_status,
    r.points,
    r.number_of_laps,
    r.dnf,
    r.dns,
    r.dsq,
    r.duration_seconds  AS race_time_seconds,      -- races: total time (classified finishers)
    r.gap_seconds,                                 -- races: gap to the winner
    r.laps_behind,                                 -- races: '+N LAP(S)'
    r.q1_seconds,
    r.q2_seconds,
    r.q3_seconds,
    g.grid_position,
    CASE WHEN en.session_name = 'Race' THEN g.grid_position - r.position END AS positions_gained,
    r.session_key IS NOT NULL AS has_result_row,
    -- The original JSON text, so the app export can write the API's exact values
    -- (e.g. the winner's gap is the integer 0, not 0.0)
    r.position_raw,
    r.duration_raw,
    r.gap_to_leader_raw,
    r.source_row,
    CASE
        WHEN r.session_key IS NULL          THEN 'Missing from results'
        WHEN r.position_status IS NOT NULL  THEN r.position_status
        WHEN r.dsq                          THEN 'DSQ'
        WHEN r.dns                          THEN 'DNS'
        WHEN en.session_name = 'Race' THEN
            CASE
                WHEN r.dnf AND r.position IS NULL         THEN 'DNF'
                WHEN r.dnf                                THEN 'DNF, classified'
                WHEN r.position IS NOT NULL AND r.laps_behind IS NOT NULL
                                                          THEN 'Lapped +' || r.laps_behind
                WHEN r.position IS NOT NULL               THEN 'Finished'
                WHEN r.laps_behind IS NOT NULL            THEN 'Not classified'
            END
        ELSE  -- Qualifying
            CASE
                WHEN r.position IS NOT NULL AND r.dnf     THEN 'DNF, classified'
                WHEN r.position IS NOT NULL               THEN 'Classified'
                WHEN r.dnf                                THEN 'DNF'
                WHEN coalesce(r.q1_seconds, r.q2_seconds, r.q3_seconds) IS NOT NULL
                                                          THEN 'Excluded'
                ELSE 'No time'
            END
    END AS result_status
FROM entered AS en
LEFT JOIN stg_session_result AS r
  ON r.session_key = en.session_key AND r.driver_number = en.driver_number
LEFT JOIN fct_starting_grid AS g
  ON g.race_session_key = en.session_key AND g.driver_number = en.driver_number;
