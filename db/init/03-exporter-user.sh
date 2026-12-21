#!/bin/sh
# Creates the role the PostgreSQL exporter connects with. It is a member of pg_monitor, which can read
# the statistics views (connections, transactions, sizes) but not the data in the tables.
# Like the other scripts in /docker-entrypoint-initdb.d, it runs once, on the first start with an empty
# data volume.
set -eu

# Same technique as 02-app-user.sh: the values go in as psql variables, so a password containing
# quotes cannot break the statement.
psql -v ON_ERROR_STOP=1 \
     --username "$POSTGRES_USER" \
     --dbname "$POSTGRES_DB" \
     -v exporter_user="$EXPORTER_DB_USER" \
     -v exporter_password="$EXPORTER_DB_PASSWORD" <<'EOSQL'
CREATE ROLE :"exporter_user" LOGIN PASSWORD :'exporter_password';

GRANT pg_monitor TO :"exporter_user";
EOSQL
