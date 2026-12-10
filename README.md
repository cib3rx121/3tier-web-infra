# 3-Tier Web Infrastructure: Nginx, Tomcat and PostgreSQL

A containerized three-tier setup for a Java web application, built with Docker.

I'm building this project step by step to learn infrastructure fundamentals hands-on: containers,
networking, reverse proxying, application servers and databases, along with the practices that keep
them secure and reliable. It is still in progress. I document each step, including the problems I hit
and how I solved them, in [docs/NOTES.md](docs/NOTES.md).

## Target architecture

```mermaid
flowchart LR
    user([Browser]) -->|"HTTP, only published port"| proxy
    proxy["Tier 1: Nginx<br/>reverse proxy"]
    app["Tier 2: Tomcat<br/>Java web app"]
    db[("Tier 3: PostgreSQL<br/>persistent volume")]
    proxy -->|"frontend network"| app
    app -->|"backend network (internal)"| db
```

| Tier         | Technology | Role                                            |
|--------------|------------|-------------------------------------------------|
| Presentation | Nginx      | Reverse proxy, static content, security headers |
| Application  | Tomcat     | Runs the Java web application (`.war`)          |
| Data         | PostgreSQL | Persistent storage                              |

## Design principles

- One container per tier, so each one can be updated, scaled and isolated independently.
- Only the reverse proxy is exposed to the host. The application and the database are reachable only
  through internal Docker networks.
- The Java application is compiled during the Docker image build (multi-stage), so Docker is the only
  prerequisite.
- Health checks control the startup order, but the application is also expected to recover on its own
  if the database goes down later.

## Progress

- [x] Install Docker Engine (CLI) on WSL2 / Ubuntu
- [x] Run Nginx manually with `docker run`
- [x] Run PostgreSQL in a container with a persistent volume
- [x] Describe the services with Docker Compose
- [x] Package the Java app and run it on Tomcat
- [x] Connect the app to PostgreSQL
- [ ] Put Nginx in front of Tomcat as a reverse proxy
- [ ] Hardening: network isolation, health checks, non-root containers, least-privilege database user
- [ ] CI pipeline with automated smoke tests

## Requirements

Docker Engine with the Compose plugin. Tested on Ubuntu 26.04 running under WSL2.

## Running it

At this stage the application tier is connected to the database: Tomcat runs a small Java application
that reads and writes notes in PostgreSQL through a connection pool, and the database schema is created
automatically on first start. Nginx still serves a static page; putting it in front of Tomcat as a
reverse proxy is the next step.

Credentials are not stored in the repository. Copy the example file and set your own password:

```
cp .env.example .env
```

`.env` is listed in `.gitignore`, so it never gets committed. Compose refuses to start if
`POSTGRES_PASSWORD` is missing.

Then start the stack:

```
docker compose up -d --build
docker compose ps
curl http://localhost:8080
```

Tomcat does not publish any port to the host. To reach it, go through the Docker network from the
Nginx container:

```
docker compose exec web wget -qO- http://app:8080/health
docker compose exec web wget -qO- http://app:8080/notes
docker compose exec web wget -qO- --post-data "text=My note" http://app:8080/notes
```

| Endpoint      | Method | Description                                                   |
|---------------|--------|---------------------------------------------------------------|
| `/health`     | GET    | `OK` (200) if the database is reachable, 503 otherwise        |
| `/notes`      | GET    | Lists the notes stored in PostgreSQL                          |
| `/notes`      | POST   | Adds a note from the `text` parameter (at most 100 characters) |
| `/hello`      | GET    | Minimal check that Tomcat is serving the application          |

`docker compose down` stops and removes the containers but keeps the database volume.
`docker compose down -v` also deletes the volume, and with it all the data.
