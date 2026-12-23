-- 01_schema.sql
-- Creates every table in its own schema. Safe to re-run: it rebuilds from zero.

DROP SCHEMA IF EXISTS support CASCADE;
CREATE SCHEMA support;
SET search_path TO support;

-- Snapshot date. Open tickets are measured up to this moment, so results
-- stay the same no matter when the project is run.
CREATE TABLE report_params (
    as_of TIMESTAMP NOT NULL
);
INSERT INTO report_params VALUES ('2026-01-01 00:00:00');

CREATE TABLE teams (
    team_id   INT PRIMARY KEY,
    team_name TEXT NOT NULL UNIQUE
);

-- Which team should own each category. Used to detect misrouted tickets.
CREATE TABLE category_routing (
    category        TEXT PRIMARY KEY,
    correct_team_id INT NOT NULL REFERENCES teams
);

CREATE TABLE sla_policies (
    priority              TEXT PRIMARY KEY,
    response_target_min   INT NOT NULL CHECK (response_target_min > 0),
    resolution_target_min INT NOT NULL CHECK (resolution_target_min > response_target_min)
);

CREATE TABLE customers (
    customer_id INT PRIMARY KEY,
    segment     TEXT NOT NULL,
    region      TEXT NOT NULL
);

CREATE TABLE tickets (
    ticket_id   INT PRIMARY KEY,
    customer_id INT NOT NULL REFERENCES customers,
    category    TEXT NOT NULL REFERENCES category_routing,
    priority    TEXT NOT NULL REFERENCES sla_policies,
    channel     TEXT NOT NULL,
    created_at  TIMESTAMP NOT NULL
);

-- Staging: accepts the export exactly as it arrives, defects included.
CREATE TABLE stg_ticket_events (
    event_id  INT,
    ticket_id INT,
    status    TEXT,
    team_id   INT,
    event_at  TIMESTAMP
);

-- Clean history: one row per status change or reassignment.
CREATE TABLE ticket_events (
    event_id  INT PRIMARY KEY,
    ticket_id INT NOT NULL REFERENCES tickets,
    status    TEXT NOT NULL CHECK (status IN
        ('New', 'Assigned', 'In Progress', 'Waiting on Customer',
         'Escalated', 'Resolved', 'Closed')),
    team_id   INT REFERENCES teams,
    event_at  TIMESTAMP NOT NULL
);
