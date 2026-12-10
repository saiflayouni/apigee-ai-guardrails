-- Read-only role for MCP Toolbox. Every tool in agent/tools.yaml only runs SELECT.
-- Run once as an admin user, then set DB_USER=toolbox_reader on the Toolbox service
-- and store its password in Secret Manager (or switch to Cloud SQL IAM auth).

CREATE ROLE toolbox_reader LOGIN PASSWORD :'reader_password';
GRANT CONNECT ON DATABASE supply_chain_db TO toolbox_reader;
GRANT USAGE ON SCHEMA public TO toolbox_reader;
GRANT SELECT ON products, shipments TO toolbox_reader;
-- No INSERT / UPDATE / DELETE, no access to other tables.
