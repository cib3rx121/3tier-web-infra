#!/bin/sh
# Smoke tests for the running stack: the endpoints work, and the hardening from step 7 is still in place.
# Run from the repository root once the stack is up:
#   docker compose up -d --wait
#   ./tests/smoke.sh
# Note: each run adds one note to the database.
set -eu

BASE_URL="${BASE_URL:-http://localhost:8080}"
failures=0

check() {
    description=$1
    shift
    if "$@" >/dev/null 2>&1; then
        echo "PASS  $description"
    else
        echo "FAIL  $description"
        failures=$((failures + 1))
    fi
}

# --- Functional tests -------------------------------------------------------------------------

landing_page_is_served() {
    curl -fsS "$BASE_URL/" | grep -q "3-Tier Web Infrastructure"
}

health_is_ok() {
    [ "$(curl -fsS "$BASE_URL/health")" = "OK" ]
}

note_can_be_added_and_listed() {
    note="Smoke test $(date +%s)"
    curl -fsS --data-urlencode "text=$note" "$BASE_URL/notes" &&
        curl -fsS "$BASE_URL/notes" | grep -qF "$note"
}

# --- Hardening tests --------------------------------------------------------------------------

nginx_hides_its_version() {
    server=$(curl -sI "$BASE_URL/" | tr -d '\r' | grep -i '^server:' | cut -d' ' -f2-)
    [ "$server" = "nginx" ]
}

tomcat_hides_its_version() {
    body=$(curl -s "$BASE_URL/this-page-does-not-exist")
    [ -n "$body" ] && ! echo "$body" | grep -q "Tomcat/"
}

# The positive check comes first, so a stopped container cannot make the negative one pass.
nginx_reaches_tomcat() {
    docker compose exec -T web nc -z -w 2 app 8080
}

nginx_cannot_reach_database() {
    ! docker compose exec -T web nc -z -w 2 db 5432
}

tomcat_is_not_root() {
    uid=$(docker compose exec -T app id -u)
    [ -n "$uid" ] && [ "$uid" != "0" ]
}

# Runs SQL in the db container as the application's user, over TCP with its password,
# the same way Tomcat connects. The variables already exist in the db container.
sql_as_app_user() {
    docker compose exec -T db sh -c \
        'PGPASSWORD="$APP_DB_PASSWORD" psql -h "$(hostname -i)" -U "$APP_DB_USER" -d "$POSTGRES_DB" -v ON_ERROR_STOP=1 -c "$1"' \
        sh "$1"
}

app_user_can_read_notes() {
    sql_as_app_user "SELECT count(*) FROM notes"
}

# Checking the error message makes sure the DELETE failed because of permissions,
# not because of a connection or login problem.
app_user_cannot_delete_notes() {
    sql_as_app_user "DELETE FROM notes" 2>&1 | grep -q "permission denied"
}

echo "Functional"
check "landing page is served by Nginx" landing_page_is_served
check "/health returns OK" health_is_ok
check "a note can be added and listed" note_can_be_added_and_listed

echo "Hardening"
check "Nginx does not reveal its version" nginx_hides_its_version
check "Tomcat error pages do not reveal its version" tomcat_hides_its_version
check "Nginx can reach Tomcat" nginx_reaches_tomcat
check "Nginx cannot reach the database" nginx_cannot_reach_database
check "Tomcat does not run as root" tomcat_is_not_root
check "app database user can read notes" app_user_can_read_notes
check "app database user cannot delete notes" app_user_cannot_delete_notes

if [ "$failures" -gt 0 ]; then
    echo "$failures test(s) failed"
    exit 1
fi
echo "All tests passed"
