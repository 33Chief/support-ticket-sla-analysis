-- 03_data_quality.sql
-- Business question: can we trust the ticket history export?
-- Step 1 counts the defects, step 2 applies documented fixes, step 3 verifies.

SET search_path TO support;

\echo '--- DQ1. Defects found in the raw export'
WITH duplicates AS (
    SELECT ROW_NUMBER() OVER (
               PARTITION BY ticket_id, INITCAP(TRIM(status)), team_id, event_at
               ORDER BY event_id
           ) AS copy_no
    FROM stg_ticket_events
)
SELECT 'Total raw rows' AS check_name, COUNT(*) AS row_count FROM stg_ticket_events
UNION ALL
SELECT 'Duplicate events', COUNT(*) FROM duplicates WHERE copy_no > 1
UNION ALL
SELECT 'Events with no matching ticket', COUNT(*)
FROM stg_ticket_events e
WHERE NOT EXISTS (SELECT 1 FROM tickets t WHERE t.ticket_id = e.ticket_id)
UNION ALL
SELECT 'Inconsistent status labels', COUNT(*)
FROM stg_ticket_events
WHERE status NOT IN ('New', 'Assigned', 'In Progress', 'Waiting on Customer',
                     'Escalated', 'Resolved', 'Closed')
UNION ALL
SELECT 'Events dated before ticket creation', COUNT(*)
FROM stg_ticket_events e
JOIN tickets t USING (ticket_id)
WHERE e.event_at < t.created_at;

-- Fixes:
--   duplicates           keep the first copy
--   orphan events        drop (the inner join removes them)
--   status labels        trim and standardize the case
--   early timestamps     move up to the ticket's creation time
TRUNCATE ticket_events;

INSERT INTO ticket_events (event_id, ticket_id, status, team_id, event_at)
WITH standardized AS (
    SELECT e.event_id,
           e.ticket_id,
           REPLACE(INITCAP(TRIM(e.status)), 'Waiting On', 'Waiting on') AS status,
           e.team_id,
           GREATEST(e.event_at, t.created_at) AS event_at
    FROM stg_ticket_events e
    JOIN tickets t USING (ticket_id)
),
ranked AS (
    SELECT *,
           ROW_NUMBER() OVER (
               PARTITION BY ticket_id, status, team_id, event_at
               ORDER BY event_id
           ) AS copy_no
    FROM standardized
)
SELECT event_id, ticket_id, status, team_id, event_at
FROM ranked
WHERE copy_no = 1;

ANALYZE;

\echo '--- DQ2. Checks after cleaning (failures should all be 0)'
SELECT 'Tickets with no history' AS check_name, COUNT(*) AS failures
FROM tickets t
WHERE NOT EXISTS (SELECT 1 FROM ticket_events e WHERE e.ticket_id = t.ticket_id)
UNION ALL
SELECT 'Tickets without exactly one New event', COUNT(*)
FROM (
    SELECT ticket_id
    FROM ticket_events
    GROUP BY ticket_id
    HAVING COUNT(*) FILTER (WHERE status = 'New') <> 1
) x
UNION ALL
SELECT 'Tickets whose first event is not New', COUNT(*)
FROM (
    SELECT DISTINCT ON (ticket_id) ticket_id, status
    FROM ticket_events
    ORDER BY ticket_id, event_at, event_id
) x
WHERE status <> 'New'
UNION ALL
SELECT 'Events dated before ticket creation', COUNT(*)
FROM ticket_events e
JOIN tickets t USING (ticket_id)
WHERE e.event_at < t.created_at;
