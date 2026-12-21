# 3-Tier Web Infrastructure: Nginx, Tomcat and PostgreSQL

[![CI](https://github.com/cib3rx121/3tier-web-infra/actions/workflows/ci.yml/badge.svg)](https://github.com/cib3rx121/3tier-web-infra/actions/workflows/ci.yml)

**English** | [Português](README.pt.md)

A containerized three-tier setup for a Java web application, built with Docker.

I built this project step by step to learn infrastructure fundamentals hands-on: containers,
networking, reverse proxying, application servers and databases, along with the practices that keep
them secure and reliable. Every step, including the problems I hit and how I solved them, is documented
in [docs/NOTES.md](docs/NOTES.md).

## Architecture

```mermaid
flowchart LR
    user([Browser]) -->|"HTTP, only published port"| proxy
    proxy["Tier 1: Nginx<br/>reverse proxy"]
    app["Tier 2: Tomcat<br/>Java web app"]
    db[("Tier 3: PostgreSQL<br/>persistent volume")]
    proxy -->|"frontend network"| app
    app -->|"backend network (internal)"| db

    subgraph mon["monitoring network"]
        prom["Prometheus"]
        graf["Grafana"]
    end
    nginxexp["nginx-exporter"]
    pgexp["postgres-exporter"]
    prom --> nginxexp
    prom --> pgexp
    graf --> prom
    nginxexp -.->|"stub_status"| proxy
    pgexp -.->|"pg_monitor role"| db
    admin([Admin]) -->|"localhost only"| graf
```

| Tier         | Technology | Role                                            |
|--------------|------------|-------------------------------------------------|
| Presentation | Nginx      | Reverse proxy, static content, security headers |
| Application  | Tomcat     | Runs the Java web application (`.war`)          |
| Data         | PostgreSQL | Persistent storage                              |

## Design principles

- One container per tier, so each one can be updated, scaled and isolated independently.
- Only the reverse proxy is exposed to the network. The application and the database are reachable only
  through internal Docker networks.
- The Java application is compiled during the Docker image build (multi-stage), so Docker is the only
  prerequisite.
- Each component gets only the privileges it needs: Tomcat runs as an unprivileged user with read-only
  application files, and the application connects to the database with a role limited to reading and
  adding notes.
- Health checks control the startup order, but the application is also expected to recover on its own
  if the database goes down later.

## Progress

- [x] Install Docker Engine (CLI) on WSL2 / Ubuntu
- [x] Run Nginx manually with `docker run`
- [x] Run PostgreSQL in a container with a persistent volume
- [x] Describe the services with Docker Compose
- [x] Package the Java app and run it on Tomcat
- [x] Connect the app to PostgreSQL
- [x] Put Nginx in front of Tomcat as a reverse proxy
- [x] Hardening: hidden server versions, separate frontend and backend networks, health checks and
  startup order, restart policy, non-root Tomcat, least-privilege database user
- [x] CI pipeline with automated smoke tests
- [x] Monitoring with Prometheus and Grafana
- [x] Edge protection in Nginx: rate limiting, request size limit and security headers

## Requirements

Docker Engine with the Compose plugin. Tested on Ubuntu 26.04 running under WSL2.

## Running it

All three tiers are wired together. Nginx is the only entry point: it serves the static landing page at
`/` itself and forwards every other request to Tomcat, which reads and writes notes in PostgreSQL
through a connection pool. The database schema is created automatically on first start.

Credentials are not stored in the repository. Copy the example file and set your own passwords: one for
the PostgreSQL superuser, one for the application's database user and one for the Grafana administrator:

```
cp .env.example .env
```

`.env` is listed in `.gitignore`, so it never gets committed. Compose refuses to start if any of the
variables is missing.

Then start the stack and try it through Nginx:

```
docker compose up -d --build
docker compose ps

curl http://localhost:8080/
curl http://localhost:8080/health
curl http://localhost:8080/notes
curl --data "text=My note" http://localhost:8080/notes
```

| Endpoint  | Method | Served by | Description                                                    |
|-----------|--------|-----------|----------------------------------------------------------------|
| `/`       | GET    | Nginx     | Static landing page                                            |
| `/health` | GET    | Tomcat    | `OK` (200) if the database is reachable, 503 otherwise         |
| `/notes`  | GET    | Tomcat    | Lists the notes stored in PostgreSQL                           |
| `/notes`  | POST   | Tomcat    | Adds a note from the `text` parameter (at most 100 characters) |
| `/hello`  | GET    | Tomcat    | Shows the container name and the client address Tomcat sees    |

Port 8080 is the only way in for users. Prometheus (9090) and Grafana (3000) are published on
`127.0.0.1` only, so they can be opened from the host machine but not from the network. Tomcat and
PostgreSQL are reachable only inside the Docker network.

`docker compose down` stops and removes the containers but keeps the database volume.
`docker compose down -v` also deletes the volume, and with it all the data.

## Monitoring

Prometheus collects metrics and Grafana shows them. Both start with the rest of the stack and live on a
separate `monitoring` network, so they never need access to the application or database networks.

| Service    | Address                 | What it does                                                |
|------------|-------------------------|-------------------------------------------------------------|
| Prometheus | `http://localhost:9090` | Scrapes metrics every 15 seconds and stores them as time series |
| Grafana    | `http://localhost:3000` | Draws the data; log in as `admin` with `GRAFANA_ADMIN_PASSWORD` |
| Exporters  | internal only           | `nginx-exporter` and `postgres-exporter` turn Nginx and PostgreSQL stats into metrics |

Both ports are published on `127.0.0.1` only, so they open from the host machine and not from the
network. The Prometheus data source is provisioned from `monitoring/grafana/datasources.yml`, so Grafana
works as soon as it starts, and the "3-Tier Stack Overview" dashboard is loaded from
`monitoring/grafana/dashboards/`: service status, Nginx requests and connections, and PostgreSQL
connections and transactions. Prometheus reaches Nginx and PostgreSQL only through the exporters, which
have their own database role (`pg_monitor`, statistics only), so the isolation between the networks is
unchanged. The configuration of each piece is explained in [docs/NOTES.md](docs/NOTES.md).

## Tests

`tests/smoke.sh` checks the running stack: that the endpoints work, that the hardening is still in place
(hidden server versions, network isolation, Tomcat not running as root, and a database user that cannot
delete data), and that monitoring works (all Prometheus targets up, the dashboard loaded, Prometheus unable
to reach Nginx or the database directly, and the monitoring ports closed to the network), and that Nginx protects the application (security
headers, the 413 limit on request size and the 429 rate limit). With the stack running:

```
./tests/smoke.sh
```

GitHub Actions runs the same script on every push and pull request to `main`
([.github/workflows/ci.yml](.github/workflows/ci.yml)): it builds the whole stack on a clean Ubuntu
machine, waits for the health checks to pass, runs the tests and prints the container logs if anything
fails.

## Running it on a server

[docs/DEPLOYMENT.md](docs/DEPLOYMENT.md) lists what to check before using this outside a development machine,
such as the host firewall, TLS and secrets. It is guidance, and none of it is tested here.

## Working with AI

I built this project with an AI assistant (Claude) working alongside me, much as I would work with a
more experienced colleague. I made the decisions, wrote the infrastructure configuration, deployed every
change and worked through everything that broke. The assistant explained concepts when I needed them,
reviewed my configuration and pointed me in the right direction when I was stuck. It also added
a few configuration lines at my request, after explaining them.

Some parts were outside what I set out to learn here, so the assistant wrote them and I reviewed them:
the Java application (my background is C and Assembly), the shell test script, the CI workflow and the
landing page. It also helped me write this documentation from what I did and learned at each step.

Each step in [docs/NOTES.md](docs/NOTES.md) records which parts were mine and which were the assistant's.
