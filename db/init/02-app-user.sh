#!/bin/sh
# Creates the role the application connects with, holding only the privileges it needs.
# Like every script in /docker-entrypoint-initdb.d, it runs once, on the first start with an
# empty data volume, after 01-schema.sql has created the table.
set -eu

# The quoted 'EOSQL' stops the shell from expanding anything in the SQL. The values are passed
# as psql variables instead: :"name" is inserted as a quoted identifier and :'name' as a
# quoted string, so a password containing quotes cannot break the statement.
psql -v ON_ERROR_STOP=1 \
     --username "$POSTGRES_USER" \
     --dbname "$POSTGRES_DB" \
     -v db_name="$POSTGRES_DB" \
     -v app_user="$APP_DB_USER" \
     -v app_password="$APP_DB_PASSWORD" <<'EOSQL'
CREATE ROLE :"app_user" LOGIN PASSWORD :'app_password';

GRANT CONNECT ON DATABASE :"db_name" TO :"app_user";
GRANT USAGE ON SCHEMA public TO :"app_user";
GRANT SELECT, INSERT ON notes TO :"app_user";
GRANT USAGE ON SEQUENCE notes_id_seq TO :"app_user";
EOSQL
