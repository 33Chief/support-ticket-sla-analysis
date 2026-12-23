-- 05_analysis.sql
-- Q1 to Q7 use tickets that are finished (Resolved or Closed).
-- Q8 covers tickets still open at the snapshot date.

SET search_path TO support;

\echo '--- Q1. How often do we miss SLA, by priority?'
SELECT COALESCE(priority, 'All')                                          AS priority,
       COUNT(*)                                                           AS tickets,
       ROUND(100.0 * AVG(response_breached::int), 1)                      AS response_breach_pct,
       ROUND(100.0 * AVG(resolution_breached::int), 1)                    AS resolution_breach_pct,
       ROUND((PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY sla_minutes) / 60)::numeric, 1) AS median_hours,
       ROUND((PERCENTILE_CONT(0.9) WITHIN GROUP (ORDER BY sla_minutes) / 60)::numeric, 1) AS p90_hours,
       CASE WHEN GROUPING(priority) = 0
            THEN ROUND(MAX(resolution_target_min) / 60.0, 0) END          AS target_hours
FROM mv_ticket_sla
WHERE NOT is_open
GROUP BY ROLLUP (priority)
ORDER BY GROUPING(priority), MAX(resolution_target_min);

\echo '--- Q2. How much does the SLA definition matter? (pausing for customer replies)'
SELECT COUNT(*)                                                           AS tickets,
       ROUND(100.0 * AVG(resolution_breached::int), 1)                    AS breach_pct_clock_paused,
       ROUND(100.0 * AVG(breached_without_pause::int), 1)                 AS breach_pct_clock_never_paused,
       COUNT(*) FILTER (WHERE breached_without_pause AND NOT resolution_breached)
                                                                          AS breaches_caused_only_by_waiting
FROM mv_ticket_sla
WHERE NOT is_open;

\echo '--- Q3. Where does ticket time go?'
SELECT i.status,
       i.sla_clock_running                                                AS counts_toward_sla,
       ROUND(SUM(i.minutes) / 60)                                         AS total_hours,
       ROUND(100.0 * SUM(i.minutes) / SUM(SUM(i.minutes)) OVER (), 1)     AS pct_of_time
FROM v_status_intervals i
JOIN mv_ticket_sla m USING (ticket_id)
WHERE NOT m.is_open
  AND i.status NOT IN ('Resolved', 'Closed')
GROUP BY i.status, i.sla_clock_running
ORDER BY total_hours DESC;

\echo '--- Q4. Which teams have the slowest queues and the most breaches?'
-- Queue time belongs to whichever team held the ticket at the time.
-- Breaches belong to the team that should own the category.
-- The "routed_ok" column removes misrouted tickets, so a team is not blamed
-- for time lost before the ticket reached it.
WITH queue_time AS (
    SELECT i.team_id,
           PERCENTILE_CONT(0.5) WITHIN GROUP (
               ORDER BY 100.0 * i.minutes / m.response_target_min)        AS median_queue_pct
    FROM v_status_intervals i
    JOIN mv_ticket_sla m USING (ticket_id)
    WHERE i.status = 'Assigned'
      AND NOT m.is_open
      AND NOT m.was_misrouted
    GROUP BY i.team_id
),
breaches AS (
    SELECT correct_team_id                                                AS team_id,
           COUNT(*)                                                       AS tickets,
           ROUND(100.0 * AVG(response_breached::int), 1)                  AS response_breach_pct,
           ROUND(100.0 * AVG(response_breached::int)
                 FILTER (WHERE NOT was_misrouted), 1)                     AS response_breach_pct_routed_ok,
           ROUND(100.0 * AVG(resolution_breached::int), 1)                AS resolution_breach_pct
    FROM mv_ticket_sla
    WHERE NOT is_open
    GROUP BY correct_team_id
)
SELECT t.team_name,
       b.tickets,
       ROUND(q.median_queue_pct::numeric, 0)                              AS median_queue_pct_of_response_target,
       b.response_breach_pct,
       b.response_breach_pct_routed_ok,
       b.resolution_breach_pct,
       RANK() OVER (ORDER BY b.resolution_breach_pct DESC)                AS breach_rank
FROM breaches b
JOIN queue_time q USING (team_id)
JOIN teams t      USING (team_id)
ORDER BY breach_rank;

\echo '--- Q5. What does each team transfer cost us?'
SELECT CASE WHEN transfers >= 2 THEN '2+' ELSE transfers::text END        AS transfers,
       COUNT(*)                                                           AS tickets,
       ROUND(100.0 * AVG(response_breached::int), 1)                      AS response_breach_pct,
       ROUND(100.0 * AVG(resolution_breached::int), 1)                    AS resolution_breach_pct
FROM mv_ticket_sla
WHERE NOT is_open
GROUP BY 1
ORDER BY 1;

\echo '--- Q6. Which categories get misrouted, and how many breaches would better routing avoid?'
-- Compares each misrouted ticket with correctly routed tickets of the same
-- category and priority. The gap is the estimated number of excess breaches.
WITH baseline AS (
    SELECT category,
           priority,
           AVG(resolution_breached::int)                                  AS expected_breach_rate
    FROM mv_ticket_sla
    WHERE NOT is_open AND NOT was_misrouted
    GROUP BY category, priority
),
by_category AS (
    SELECT m.category,
           COUNT(*)                                                       AS tickets,
           COUNT(*) FILTER (WHERE m.was_misrouted)                        AS misrouted,
           COUNT(*) FILTER (WHERE m.was_misrouted AND m.resolution_breached) AS misrouted_breaches,
           SUM(b.expected_breach_rate) FILTER (WHERE m.was_misrouted)     AS expected_breaches
    FROM mv_ticket_sla m
    JOIN baseline b USING (category, priority)
    WHERE NOT m.is_open
    GROUP BY m.category
)
SELECT category,
       tickets,
       misrouted,
       ROUND(100.0 * misrouted / tickets, 1)                              AS misrouted_pct,
       ROUND(misrouted_breaches - expected_breaches)                      AS avoidable_breaches,
       ROUND(100.0 * SUM(misrouted_breaches - expected_breaches)
                 OVER (ORDER BY misrouted_breaches - expected_breaches DESC)
             / SUM(misrouted_breaches - expected_breaches) OVER (), 1)    AS cumulative_pct
FROM by_category
ORDER BY avoidable_breaches DESC;

\echo '--- Q6b. Avoidable breaches as a share of all breaches'
WITH baseline AS (
    SELECT category, priority, AVG(resolution_breached::int) AS expected_breach_rate
    FROM mv_ticket_sla
    WHERE NOT is_open AND NOT was_misrouted
    GROUP BY category, priority
)
SELECT COUNT(*) FILTER (WHERE m.resolution_breached)                      AS all_breaches,
       ROUND(SUM(m.resolution_breached::int - b.expected_breach_rate)
             FILTER (WHERE m.was_misrouted))                              AS avoidable_breaches,
       ROUND(100.0 * SUM(m.resolution_breached::int - b.expected_breach_rate)
             FILTER (WHERE m.was_misrouted)
             / COUNT(*) FILTER (WHERE m.resolution_breached), 1)          AS avoidable_pct
FROM mv_ticket_sla m
JOIN baseline b USING (category, priority)
WHERE NOT m.is_open;

\echo '--- Q7a. Do weekend tickets wait longer?'
SELECT CASE WHEN EXTRACT(ISODOW FROM created_at) >= 6 THEN 'Weekend' ELSE 'Weekday' END AS created_on,
       COUNT(*)                                                           AS tickets,
       ROUND(100.0 * AVG(response_breached::int), 1)                      AS response_breach_pct,
       ROUND(100.0 * AVG(resolution_breached::int), 1)                    AS resolution_breach_pct
FROM mv_ticket_sla
WHERE NOT is_open
GROUP BY 1
ORDER BY 1;

\echo '--- Q7b. Is performance getting better or worse?'
WITH monthly AS (
    SELECT DATE_TRUNC('month', created_at)::date                          AS month,
           COUNT(*)                                                       AS tickets,
           100.0 * AVG(resolution_breached::int)                          AS breach_pct
    FROM mv_ticket_sla
    WHERE NOT is_open
    GROUP BY 1
)
SELECT month,
       tickets,
       ROUND(breach_pct, 1)                                               AS breach_pct,
       ROUND(breach_pct - LAG(breach_pct) OVER (ORDER BY month), 1)       AS change_vs_prior_month,
       ROUND(AVG(breach_pct) OVER (ORDER BY month ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 1)
                                                                          AS rolling_3_month_pct
FROM monthly
ORDER BY month;

\echo '--- Q8. Which open tickets need attention first?'
SELECT CASE
           WHEN resolution_breached                              THEN '1. Already breached'
           WHEN sla_minutes >= 0.75 * resolution_target_min      THEN '2. At risk (75%+ of SLA used)'
           ELSE                                                       '3. On track'
       END                                                                AS sla_state,
       COUNT(*)                                                           AS open_tickets,
       COUNT(*) FILTER (WHERE priority IN ('Urgent', 'High'))             AS urgent_or_high,
       COUNT(*) FILTER (WHERE current_status = 'Waiting on Customer')     AS waiting_on_customer
FROM mv_ticket_sla
WHERE is_open
GROUP BY 1
ORDER BY 1;
