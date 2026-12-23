-- 02_load_data.sql
-- Loads the CSVs. Run psql from the repository root so the paths resolve.

SET search_path TO support;

\copy teams FROM 'data/teams.csv' WITH (FORMAT csv, HEADER)
\copy category_routing FROM 'data/category_routing.csv' WITH (FORMAT csv, HEADER)
\copy sla_policies FROM 'data/sla_policies.csv' WITH (FORMAT csv, HEADER)
\copy customers FROM 'data/customers.csv' WITH (FORMAT csv, HEADER)
\copy tickets FROM 'data/tickets.csv' WITH (FORMAT csv, HEADER)
\copy stg_ticket_events FROM 'data/ticket_events_raw_1.csv' WITH (FORMAT csv, HEADER)
\copy stg_ticket_events FROM 'data/ticket_events_raw_2.csv' WITH (FORMAT csv, HEADER)
