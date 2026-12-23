# Support Ticket SLA Analysis (PostgreSQL)

**Business question:** Why does a support organization miss its service targets, and what should it fix first?

I analyzed 20,000 support tickets and about 125,000 status-change events in SQL to find where tickets stall, which teams are affected, and how many missed targets better routing could prevent.

> The company and data are fictional. I generated the data with [a script](data/generate_data.py) that plants realistic problems (misrouting, a slow queue, messy records). The findings show the method, not results from a real employer.

## Key findings

| Finding | Evidence |
|---|---|
| **Sending tickets to the wrong team is the clearest fixable cause.** | Misrouted tickets are 14% of volume but 32% of resolution breaches. They miss the resolution target 22.0% of the time, against 7.4% for correctly routed tickets. |
| **Two categories account for over half of the avoidable breaches.** | Integration Error and Bug Report make up 56% of the estimated 369 avoidable breaches. |
| **The Technical team also has a queue problem.** | Even when tickets are routed correctly, Technical misses first response 36.6% of the time. The next highest team is at 14.7%. |
| **Weekend tickets wait longer.** | The first-response breach rate is 45.7% for weekend tickets and 22.8% for weekday tickets. |
| **The SLA definition changes the story.** | The resolution breach rate is 9.4% when the clock pauses for customer replies, and 23.4% when it doesn't. |

## Recommendations

1. **Fix intake for Integration Error and Bug Report first.** Add required fields to the ticket form and route on them automatically. If misrouted tickets performed like correctly routed ones, total resolution breaches would fall by about 20%.
2. **Review Technical's queue separately.** Better routing alone won't fix its response times. Compare staffing with ticket volume before deciding on headcount.
3. **Test weekend triage coverage** for Urgent and High tickets.
4. **Agree on one SLA definition** and publish it with every report.

## Process

```mermaid
flowchart LR
    A[New] --> B[Assigned to a team]
    B -->|wrong team| B
    B --> C[In Progress]
    C <-->|SLA clock pauses| D[Waiting on Customer]
    C --> E[Escalated]
    C --> F[Resolved]
    E --> F
    F -->|reopened| C
    F --> G[Closed]
```

## Selected SQL

**Measuring time in each status.** `LEAD` finds when the next event began, which is when the current status ended.

```sql
SELECT ticket_id,
       status,
       team_id,
       event_at AS started_at,
       LEAD(event_at) OVER (PARTITION BY ticket_id ORDER BY event_at, event_id) AS next_event_at
FROM ticket_events;
```

**Estimating avoidable breaches.** Each misrouted ticket is compared with correctly routed tickets of the same category and priority.

```sql
WITH baseline AS (
    SELECT category, priority, AVG(resolution_breached::int) AS expected_breach_rate
    FROM mv_ticket_sla
    WHERE NOT is_open AND NOT was_misrouted
    GROUP BY category, priority
)
SELECT ROUND(SUM(m.resolution_breached::int - b.expected_breach_rate)) AS avoidable_breaches
FROM mv_ticket_sla m
JOIN baseline b USING (category, priority)
WHERE NOT m.is_open AND m.was_misrouted;
```

| Category | Misrouted | Avoidable breaches | Cumulative share |
|---|---:|---:|---:|
| Integration Error | 37.1% | 139 | 37.6% |
| Bug Report | 21.3% | 68 | 56.2% |
| Invoice Dispute | 13.4% | 51 | 70.1% |
| Contract Change | 14.9% | 42 | 81.5% |
| Refund Request | 10.4% | 38 | 92.0% |
| Password Reset | 2.8% | 16 | 96.2% |
| How-To Question | 6.0% | 14 | 100.0% |

**Query tuning.** Two indexes cut a customer history lookup from about 19 ms to under 1 ms by replacing full table scans with index scans. See [06_optimization.sql](sql/06_optimization.sql). Timings vary by machine.

## Repository guide

| File | Purpose |
|---|---|
| [docs/requirements.md](docs/requirements.md) | Stakeholders, business rules, user stories, acceptance criteria |
| [sql/01_schema.sql](sql/01_schema.sql) | Tables, keys, and constraints |
| [sql/02_load_data.sql](sql/02_load_data.sql) | CSV load, with raw events going to staging |
| [sql/03_data_quality.sql](sql/03_data_quality.sql) | Defect counts, cleaning rules, and checks |
| [sql/04_views.sql](sql/04_views.sql) | Shared definitions of time in status and SLA breach |
| [sql/05_analysis.sql](sql/05_analysis.sql) | The analysis, one business question per query |
| [sql/06_optimization.sql](sql/06_optimization.sql) | `EXPLAIN ANALYZE` before and after indexing |
| [results/analysis_output.txt](results/analysis_output.txt) | Full output of the analysis queries |

**SQL used:** window functions (`LEAD`, `LAG`, `ROW_NUMBER`, `RANK`, running totals), multi-step CTEs, `FILTER`, `ROLLUP`, percentiles, anti-joins, views, a materialized view, constraints, and indexing.

## Run it

Requires PostgreSQL 13 or later. From the repository root:

```bash
createdb support_sla
psql -d support_sla -f run_all.sql
```

The CSVs are included. To regenerate them, run `python3 data/generate_data.py`.

## Assumptions and limits

- SLA time runs around the clock. A business-hours calendar would change the breach rates.
- Breach rates cover finished tickets only. December may look slightly better than it was, because its slowest tickets were still open at the January 1, 2026 snapshot.
- The avoidable-breach figure is an estimate. It assumes misrouted tickets are otherwise similar to correctly routed ones in the same category and priority.
- The data has no agent schedules, so it can show that a queue is slow but not whether staffing is the cause.
