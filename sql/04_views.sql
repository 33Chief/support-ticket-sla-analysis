-- 04_views.sql
-- Turns raw events into two reusable layers, so every analysis query shares
-- one definition of "time in status" and "SLA breach".

SET search_path TO support;

-- One row per period a ticket spent in a status.
-- LEAD finds when the next event started, which is when this one ended.
CREATE OR REPLACE VIEW v_status_intervals AS
WITH ordered AS (
    SELECT ticket_id,
           event_id,
           status,
           team_id,
           event_at AS started_at,
           LEAD(event_at) OVER (PARTITION BY ticket_id ORDER BY event_at, event_id) AS next_event_at
    FROM ticket_events
)
SELECT o.ticket_id,
       o.event_id,
       o.status,
       o.team_id,
       o.started_at,
       COALESCE(o.next_event_at, p.as_of) AS ended_at,
       EXTRACT(EPOCH FROM COALESCE(o.next_event_at, p.as_of) - o.started_at) / 60.0 AS minutes,
       -- SLA rule: the clock pauses while we wait on the customer
       o.status IN ('New', 'Assigned', 'In Progress', 'Escalated') AS sla_clock_running,
       o.next_event_at IS NULL AS is_current
FROM ordered o
CROSS JOIN report_params p;

-- One row per ticket with its SLA results.
CREATE MATERIALIZED VIEW mv_ticket_sla AS
WITH time_totals AS (
    SELECT ticket_id,
           SUM(minutes) FILTER (WHERE sla_clock_running)                AS sla_minutes,
           COALESCE(SUM(minutes) FILTER (WHERE status = 'Waiting on Customer'), 0) AS waiting_minutes,
           MIN(started_at) FILTER (WHERE status = 'In Progress')        AS first_response_at,
           MAX(status) FILTER (WHERE is_current)                        AS current_status
    FROM v_status_intervals
    GROUP BY ticket_id
),
assignments AS (
    SELECT ticket_id,
           team_id,
           LAG(team_id) OVER w AS previous_team_id,
           ROW_NUMBER() OVER w AS assignment_no
    FROM ticket_events
    WHERE status = 'Assigned'
    WINDOW w AS (PARTITION BY ticket_id ORDER BY event_at, event_id)
),
routing AS (
    SELECT ticket_id,
           MAX(team_id) FILTER (WHERE assignment_no = 1)            AS first_team_id,
           COUNT(*) FILTER (WHERE previous_team_id <> team_id)      AS transfers
    FROM assignments
    GROUP BY ticket_id
)
SELECT t.ticket_id,
       t.customer_id,
       t.category,
       t.priority,
       t.channel,
       t.created_at,
       tt.current_status,
       tt.current_status NOT IN ('Resolved', 'Closed')              AS is_open,
       cr.correct_team_id,
       r.first_team_id,
       r.first_team_id <> cr.correct_team_id                        AS was_misrouted,
       COALESCE(r.transfers, 0)                                     AS transfers,
       EXTRACT(EPOCH FROM COALESCE(tt.first_response_at, p.as_of) - t.created_at) / 60.0
                                                                    AS response_minutes,
       tt.sla_minutes,
       tt.waiting_minutes,
       s.response_target_min,
       s.resolution_target_min,
       EXTRACT(EPOCH FROM COALESCE(tt.first_response_at, p.as_of) - t.created_at) / 60.0
           > s.response_target_min                                  AS response_breached,
       tt.sla_minutes > s.resolution_target_min                     AS resolution_breached,
       -- What the breach flag would be if waiting time were not excluded
       tt.sla_minutes + tt.waiting_minutes > s.resolution_target_min AS breached_without_pause
FROM tickets t
JOIN time_totals tt      USING (ticket_id)
LEFT JOIN routing r      USING (ticket_id)
JOIN sla_policies s      USING (priority)
JOIN category_routing cr USING (category)
CROSS JOIN report_params p;

CREATE UNIQUE INDEX ux_mv_ticket_sla ON mv_ticket_sla (ticket_id);
ANALYZE mv_ticket_sla;
