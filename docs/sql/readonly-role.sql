-- Read-only role for MCP Toolbox. Every tool in agent/tools.yaml only runs SELECT.
-- Run as an admin user with:  psql -v reader_password='...' -f docs/sql/readonly-role.sql
-- Safe to run again: it creates the role once and only resets its password after.

SELECT 'CREATE ROLE toolbox_reader LOGIN'
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'toolbox_reader') \gexec

ALTER ROLE toolbox_reader WITH LOGIN PASSWORD :'reader_password';
GRANT CONNECT ON DATABASE supply_chain_db TO toolbox_reader;
GRANT USAGE ON SCHEMA public TO toolbox_reader;
GRANT SELECT ON products, shipments TO toolbox_reader;
-- No INSERT / UPDATE / DELETE, and no access to other tables.
