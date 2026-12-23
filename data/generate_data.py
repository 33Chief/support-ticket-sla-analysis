"""Generate synthetic support-ticket data (standard library only).

The data is fictional. A few operational problems and data-quality defects are
built in on purpose so the SQL has something real to find:
  * some categories are often routed to the wrong team first
  * one team works through its queue more slowly than the others
  * weekend tickets wait longer
  * the event export contains duplicates, inconsistent status labels,
    orphan rows and a few timestamps earlier than ticket creation

Usage: python3 data/generate_data.py
"""
import csv
import math
import random
from datetime import datetime, timedelta
from pathlib import Path

random.seed(42)
OUT = Path(__file__).parent
START, AS_OF = datetime(2025, 1, 1), datetime(2026, 1, 1)
N_TICKETS, N_CUSTOMERS = 20_000, 1_500

TEAMS = {1: "Tier 1 Support", 2: "Billing", 3: "Technical", 4: "Account Management"}
# Multiplier on time spent waiting in each team's queue
QUEUE_FACTOR = {1: 0.8, 2: 1.0, 3: 1.9, 4: 1.1}
# category: (correct team, share of tickets, chance of being misrouted)
CATEGORIES = {
    "Password Reset": (1, 0.22, 0.03),
    "How-To Question": (1, 0.18, 0.06),
    "Invoice Dispute": (2, 0.16, 0.14),
    "Refund Request": (2, 0.10, 0.10),
    "Integration Error": (3, 0.13, 0.38),
    "Bug Report": (3, 0.13, 0.22),
    "Contract Change": (4, 0.08, 0.16),
}
# priority: (share, first-response target in minutes, resolution target in minutes)
PRIORITIES = {
    "Urgent": (0.08, 60, 480),
    "High": (0.22, 240, 1440),
    "Medium": (0.45, 480, 4320),
    "Low": (0.25, 1440, 7200),
}


def pick(options, weights):
    return random.choices(list(options), weights=list(weights))[0]


def duration(median_minutes, sigma=0.7):
    return max(1.0, random.lognormvariate(math.log(median_minutes), sigma))


def write(name, header, rows):
    with open(OUT / name, "w", newline="") as f:
        w = csv.writer(f, lineterminator="\n")
        w.writerow(header)
        w.writerows(rows)
    print(f"{name}: {len(rows):,} rows")


def created_time():
    while True:
        t = START + timedelta(minutes=random.randrange(365 * 24 * 60))
        keep = 0.45 if t.weekday() >= 5 else 1.0
        keep *= 1.0 if 8 <= t.hour < 19 else 0.25
        if random.random() < keep:
            return t


def ticket_events(created, category, priority):
    """Return [(status, team_id, timestamp)] up to the snapshot date."""
    correct, _, misroute = CATEGORIES[category]
    _, response_target, resolution_target = PRIORITIES[priority]
    weekend = 1.8 if created.weekday() >= 5 else 1.0
    now, events = created, [("New", "", created)]

    def step(status, team, minutes_before):
        nonlocal now
        now += timedelta(minutes=minutes_before)
        events.append((status, team, now))

    def queue(team):
        return duration(response_target * 0.30 * QUEUE_FACTOR[team] * weekend)

    triage = duration(response_target * 0.12 * weekend)
    if random.random() < misroute:
        wrong = random.choice([t for t in TEAMS if t != correct])
        step("Assigned", wrong, triage)
        triage = queue(wrong) + duration(resolution_target * 0.12)
        if random.random() < 0.15:  # bounced a second time
            second = random.choice([t for t in TEAMS if t not in (correct, wrong)])
            step("Assigned", second, triage)
            triage = queue(second) + duration(resolution_target * 0.12)
    step("Assigned", correct, triage)
    step("In Progress", correct, queue(correct))
    work = duration(resolution_target * 0.30, 0.65)
    if random.random() < 0.42:
        part = random.uniform(0.2, 0.7)
        step("Waiting on Customer", correct, work * part)
        step("In Progress", correct, duration(resolution_target * 0.35, 0.8))
        work *= 1 - part
    if random.random() < 0.10:
        step("Escalated", correct, work)
        work = duration(resolution_target * 0.30)
    step("Resolved", correct, work)
    if random.random() < 0.05:
        step("In Progress", correct, duration(1440))
        step("Resolved", correct, duration(resolution_target * 0.15))
    step("Closed", correct, 2880)
    return [e for e in events if e[2] < AS_OF]


customers = [
    (i, pick(["SMB", "Mid-Market", "Enterprise"], [60, 28, 12]),
     pick(["Northeast", "South", "Midwest", "West"], [28, 32, 20, 20]))
    for i in range(1, N_CUSTOMERS + 1)
]

tickets, events = [], []
for ticket_id, created in enumerate(sorted(created_time() for _ in range(N_TICKETS)), 1):
    category = pick(CATEGORIES, [c[1] for c in CATEGORIES.values()])
    priority = pick(PRIORITIES, [p[0] for p in PRIORITIES.values()])
    channel = pick(["Email", "Web Form", "Phone", "Chat"], [40, 30, 12, 18])
    tickets.append((ticket_id, random.randint(1, N_CUSTOMERS), category, priority, channel, created))
    events += [(ticket_id, s, t, at) for s, t, at in ticket_events(created, category, priority)]

# Deliberate defects in the event export
dirty = []
for ticket_id, status, team, at in events:
    r = random.random()
    if r < 0.02:
        status = random.choice([status.upper(), status.lower(), f" {status} "])
    elif r < 0.03 and status == "New":
        at -= timedelta(minutes=random.randint(5, 90))
    dirty.append((ticket_id, status, team, at))
    if random.random() < 0.01:
        dirty.append((ticket_id, status, team, at))
dirty += [(900_000 + i, "New", "", START + timedelta(days=i)) for i in range(120)]
dirty.sort(key=lambda e: e[3])

stamp = "%Y-%m-%d %H:%M:%S"
write("teams.csv", ["team_id", "team_name"], list(TEAMS.items()))
write("category_routing.csv", ["category", "correct_team_id"], [(c, v[0]) for c, v in CATEGORIES.items()])
write("sla_policies.csv", ["priority", "response_target_min", "resolution_target_min"],
      [(p, v[1], v[2]) for p, v in PRIORITIES.items()])
write("customers.csv", ["customer_id", "segment", "region"], customers)
write("tickets.csv", ["ticket_id", "customer_id", "category", "priority", "channel", "created_at"],
      [(*t[:5], t[5].strftime(stamp)) for t in tickets])
raw = [(i, a, b, c, d.strftime(stamp)) for i, (a, b, c, d) in enumerate(dirty, 1)]
half = len(raw) // 2  # two files, to keep each one small
for part, rows in enumerate((raw[:half], raw[half:]), 1):
    write(f"ticket_events_raw_{part}.csv", ["event_id", "ticket_id", "status", "team_id", "event_at"], rows)
