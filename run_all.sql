-- Builds the whole project. From the repository root:
--   createdb support_sla
--   psql -d support_sla -f run_all.sql
\set ON_ERROR_STOP on
\pset pager off
\i sql/01_schema.sql
\i sql/02_load_data.sql
\i sql/03_data_quality.sql
\i sql/04_views.sql
\i sql/05_analysis.sql
\i sql/06_optimization.sql
