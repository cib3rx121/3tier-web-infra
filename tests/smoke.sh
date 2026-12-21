#!/bin/sh
# Smoke tests for the running stack: the endpoints work, the hardening from step 7 is still in place,
# the monitoring stack from step 9 is collecting data, and Nginx protects the application (step 10).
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

# The monitoring services have no health check, so right after "docker compose up --wait" Prometheus may
# not have scraped every target yet. These tests retry for up to a minute before failing.
check_eventually() {
    description=$1
    shift
    attempt=0
    while [ "$attempt" -lt 20 ]; do
        if "$@" >/dev/null 2>&1; then
            echo "PASS  $description"
            return 0
        fi
        attempt=$((attempt + 1))
        sleep 3
    done
    echo "FAIL  $description"
    failures=$((failures + 1))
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

# --- Monitoring tests -------------------------------------------------------------------------

PROMETHEUS_URL="${PROMETHEUS_URL:-http://localhost:9090}"
GRAFANA_URL="${GRAFANA_URL:-http://localhost:3000}"

# Prints the value of the first series of a PromQL query, or nothing if the query returns no series.
prom_query() {
    curl -fsS -G "$PROMETHEUS_URL/api/v1/query" --data-urlencode "query=$1" |
        python3 -c 'import sys, json
result = json.load(sys.stdin)["data"]["result"]
print(result[0]["value"][1] if result else "")'
}

all_targets_are_up() {
    [ "$(prom_query 'count(up)')" = "3" ] && [ -z "$(prom_query 'count(up == 0)')" ]
}

nginx_metrics_are_collected() {
    [ "$(prom_query 'nginx_up')" = "1" ] && [ -n "$(prom_query 'nginx_http_requests_total')" ]
}

postgres_metrics_are_collected() {
    [ "$(prom_query 'pg_up')" = "1" ] && [ -n "$(prom_query 'pg_stat_database_numbackends{datname="dbapp"}')" ]
}

# The password is passed to curl through its config on stdin, so it never shows up in the process list.
grafana_has_the_dashboard() {
    password=$(grep '^GRAFANA_ADMIN_PASSWORD=' .env | cut -d= -f2-)
    printf 'user = "admin:%s"\n' "$password" |
        curl -fsS -K - "$GRAFANA_URL/api/search" | grep -q '"uid":"stack-overview"'
}

# The failure must be a name that does not resolve, not some unrelated error.
prometheus_cannot_reach_nginx() {
    docker compose exec -T prometheus wget -qO- -T 2 http://web:8081/stub_status 2>&1 | grep -q "bad address"
}

prometheus_cannot_reach_database() {
    docker compose exec -T prometheus wget -qO- -T 2 http://db:5432 2>&1 | grep -q "bad address"
}

# "docker compose port" prints the host address of a published port, or ":0" if there is none.
monitoring_ports_are_local_only() {
    docker compose port prometheus 9090 | grep -q '^127\.0\.0\.1:' &&
        docker compose port grafana 3000 | grep -q '^127\.0\.0\.1:'
}

exporters_are_not_published() {
    ! docker compose port nginx-exporter 9113 2>/dev/null | grep -qE ':[1-9][0-9]*$' &&
        ! docker compose port postgres-exporter 9187 2>/dev/null | grep -qE ':[1-9][0-9]*$'
}

sql_as_exporter_user() {
    docker compose exec -T db sh -c \
        'PGPASSWORD="$EXPORTER_DB_PASSWORD" psql -h "$(hostname -i)" -U "$EXPORTER_DB_USER" -d "$POSTGRES_DB" -v ON_ERROR_STOP=1 -c "$1"' \
        sh "$1"
}

exporter_user_can_read_statistics() {
    sql_as_exporter_user "SELECT count(*) FROM pg_stat_database"
}

exporter_user_cannot_read_notes() {
    sql_as_exporter_user "SELECT * FROM notes" 2>&1 | grep -q "permission denied"
}

# --- Edge protection tests --------------------------------------------------------------------

# Checks the static page and a response proxied from Tomcat, because the headers are set in Nginx.
security_headers_are_set() {
    for url in "$BASE_URL/" "$BASE_URL/health"; do
        headers=$(curl -sI "$url" | tr -d '\r')
        echo "$headers" | grep -qi '^x-content-type-options: nosniff' || return 1
        echo "$headers" | grep -qi '^x-frame-options: deny' || return 1
        echo "$headers" | grep -qi '^referrer-policy: no-referrer' || return 1
    done
}

oversized_body_is_rejected() {
    code=$(head -c 20000 /dev/zero | tr '\0' a | curl -s -o /dev/null -w '%{http_code}' --data-binary @- "$BASE_URL/notes")
    [ "$code" = "413" ]
}

# Sends a burst well above the allowed rate and expects at least one 429. The bucket takes about two
# seconds to refill, so the test waits before returning and does not affect whatever runs next.
rate_limit_rejects_a_burst() {
    seen=0
    for _ in $(seq 1 60); do
        code=$(curl -s -o /dev/null -w '%{http_code}' "$BASE_URL/health")
        if [ "$code" = "429" ]; then
            seen=1
        fi
    done
    sleep 3
    [ "$seen" = "1" ]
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

echo "Monitoring"
check_eventually "all Prometheus targets are up" all_targets_are_up
check_eventually "Nginx metrics are collected" nginx_metrics_are_collected
check_eventually "PostgreSQL metrics are collected" postgres_metrics_are_collected
check_eventually "Grafana has the dashboard" grafana_has_the_dashboard
check "Prometheus and Grafana are published on localhost only" monitoring_ports_are_local_only
check "the exporters are not published" exporters_are_not_published
check "Prometheus cannot reach Nginx directly" prometheus_cannot_reach_nginx
check "Prometheus cannot reach the database directly" prometheus_cannot_reach_database
check "exporter database user can read statistics" exporter_user_can_read_statistics
check "exporter database user cannot read notes" exporter_user_cannot_read_notes

# This group goes last: the burst test empties the rate limit bucket.
echo "Edge protection"
check "security headers are set" security_headers_are_set
check "a request body over the limit is rejected with 413" oversized_body_is_rejected
check "the rate limit rejects a burst with 429" rate_limit_rejects_a_burst

if [ "$failures" -gt 0 ]; then
    echo "$failures test(s) failed"
    exit 1
fi
echo "All tests passed"
