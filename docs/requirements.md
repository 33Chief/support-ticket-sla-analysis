# Requirements: SLA Performance Reporting

*Fictional scenario written for a portfolio project.*

## Problem

Support leaders know that service targets are being missed, but not where or why. Teams calculate breaches differently, so meetings go to debating the numbers instead of fixing the process.

## Goal

Give leaders one trusted measure of SLA performance, and show which process change would prevent the most breaches.

## Stakeholders

| Stakeholder | Needs to decide |
|---|---|
| Head of Support | Which improvement to fund first |
| Team leads | Which open tickets to work on now |
| Support operations | How to change intake and routing rules |
| Account managers | Which customers were affected |

## Scope

**In scope:** tickets created in 2025, first-response and resolution SLAs, routing, queue time, and open-ticket risk.

**Out of scope:** individual agent performance, customer satisfaction, and staffing cost.

## Business rules

| ID | Rule |
|---|---|
| BR-1 | First response is the time from ticket creation to the first "In Progress" event. |
| BR-2 | The resolution clock runs in New, Assigned, In Progress, and Escalated. |
| BR-3 | The resolution clock pauses in Waiting on Customer and stops in Resolved and Closed. |
| BR-4 | If a ticket is reopened, the clock resumes from its previous total. |
| BR-5 | A ticket is misrouted if its first assigned team is not the team that owns its category. |
| BR-6 | Open tickets are measured up to the report snapshot date. |

| Priority | First response | Resolution |
|---|---:|---:|
| Urgent | 1 hour | 8 hours |
| High | 4 hours | 24 hours |
| Medium | 8 hours | 72 hours |
| Low | 24 hours | 120 hours |

## User stories

**US-1.** As the Head of Support, I want breach rates by priority and team, so that I know where to focus.
- Given a finished ticket, when its resolution clock exceeds the target for its priority, then it counts as breached.
- Given a misrouted ticket, when team results are shown, then a separate rate excludes misrouted tickets.
- *Delivered by:* Q1, Q4

**US-2.** As a support operations analyst, I want to see which categories are misrouted, so that I can fix the rules that cause the most breaches.
- Given a category, when I view the report, then I see its misrouted percentage and estimated avoidable breaches.
- Categories are sorted by avoidable breaches, with a cumulative percentage.
- *Delivered by:* Q5, Q6

**US-3.** As a team lead, I want open tickets grouped by SLA risk, so that my team works on the right ones first.
- Given an open ticket that has used at least 75% of its resolution target, when it has not yet breached, then it shows as "At risk".
- *Delivered by:* Q8

**US-4.** As a report user, I want data defects counted and fixed by documented rules, so that I can trust the results.
- Duplicate events, orphan events, inconsistent labels, and impossible dates are each counted before cleaning.
- After cleaning, every validation check returns zero failures.
- *Delivered by:* `03_data_quality.sql`

## Open questions for stakeholders

1. Should the clock run around the clock or only in business hours?
2. Which team should own a breach that happened while another team held the ticket?
3. Does an automated reply count as a first response?
