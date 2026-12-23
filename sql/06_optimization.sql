-- 06_optimization.sql
-- Scenario: a support lead opens one customer's page and needs the full history
-- of that customer's tickets. This lookup runs constantly, so it must be fast.

SET search_path TO support;

DROP INDEX IF EXISTS ix_events_ticket_time;
DROP INDEX IF EXISTS ix_tickets_customer;

\echo '--- BEFORE: no supporting indexes'
EXPLAIN (ANALYZE, COSTS OFF)
SELECT e.ticket_id, e.status, e.team_id, e.event_at
FROM tickets t
JOIN ticket_events e USING (ticket_id)
WHERE t.customer_id = 42
ORDER BY e.ticket_id, e.event_at;

CREATE INDEX ix_tickets_customer   ON tickets (customer_id);
CREATE INDEX ix_events_ticket_time ON ticket_events (ticket_id, event_at);
ANALYZE tickets;
ANALYZE ticket_events;

\echo '--- AFTER: indexes on the filter and join columns'
EXPLAIN (ANALYZE, COSTS OFF)
SELECT e.ticket_id, e.status, e.team_id, e.event_at
FROM tickets t
JOIN ticket_events e USING (ticket_id)
WHERE t.customer_id = 42
ORDER BY e.ticket_id, e.event_at;
