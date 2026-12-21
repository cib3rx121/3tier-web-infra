# Learning Log

**English** | [Português](NOTES.pt.md)

Notes on each step of the project: what I did, what I learned and the problems I ran into.

## Step 1a: Installing Docker Engine on WSL2

Environment: Windows with WSL2, Ubuntu 26.04 LTS, systemd enabled.

I installed Docker Engine from Docker's official apt repository and use it from the command line only,
without Docker Desktop. This is closer to how Docker runs on a real Linux server.

### What I did

1. Added Docker's GPG key and apt repository, then installed `docker-ce`, `docker-ce-cli`,
   `containerd.io`, `docker-buildx-plugin` and `docker-compose-plugin`.
2. Enabled the service at boot with `systemctl enable docker`.
3. Added my user to the `docker` group so I can run `docker` without `sudo`.
4. Checked the installation with `docker version`, `docker compose version` and `docker run hello-world`.

### What I learned

Docker is a client-server system. The `docker` command is only a client that sends requests to the
daemon (`dockerd`) through a Unix socket at `/run/docker.sock`. `docker version` shows both sides, so if
only the Client section appears, the daemon is either not running or I don't have access to its socket.

The daemon delegates the actual work to other components:

```
docker (CLI) -> dockerd -> containerd -> runc -> container
```

`runc` is the piece that creates the container, which is just a regular Linux process isolated with
namespaces and limited with cgroups. Unlike a virtual machine, a container shares the host's kernel.

Being in the `docker` group is effectively the same as having root access. The daemon runs as root, so
anyone who can talk to its socket can, for example, start a container that mounts the host's entire
filesystem. Access to this group should be handled as carefully as `sudo`.

An image is a read-only template. A container is a running instance created from an image.

### Troubleshooting: timeout when pulling hello-world

The first `docker run hello-world` failed with:

```
Error response from daemon: ... Get "https://registry-1.docker.io/v2/library/hello-world/manifests/sha256:...":
net/http: timeout awaiting response headers
```

Two details in the message helped narrow it down. First, the error came from the daemon, which is the
component that downloads images. If a proxy were needed, it would have to be configured for the daemon's
systemd service and not just in my shell. Second, the URL already included the image digest, which means
DNS resolution and the first request to Docker Hub had worked. The network was reachable, just unreliable.

Running the command again worked, so it was a temporary network problem. If it had kept failing, my next
checks would have been:

- `curl -sI https://registry-1.docker.io/v2/` to test connectivity outside Docker (a `401` response is expected)
- `env | grep -i proxy` to look for proxy settings
- `journalctl -u docker` to read the daemon logs
- VPN or MTU issues, which are common under WSL2

## Setting up Git and GitHub

Before writing any infrastructure code I set up version control, so the history of the project shows
how it evolved.

### What I did

1. Initialized the repository and renamed the default branch from `master` to `main` with
   `git branch -m main`. I also set `init.defaultBranch main` globally so new repositories start on `main`.
2. Configured my identity globally (`user.name` and `user.email`).
3. Enabled "Keep my email addresses private" and "Block command line pushes that expose my email" on
   GitHub, and used my GitHub noreply address as `user.email`.
4. Generated an Ed25519 SSH key pair, added the public key to GitHub and checked it with
   `ssh -T git@github.com`.
5. Created an empty repository on GitHub, added it as the `origin` remote and pushed with
   `git push -u origin main`.

### What I learned

`user.name` and `user.email` are just labels stored in each commit. Git does not verify them, and they
have nothing to do with authentication. GitHub links a commit to an account by matching the email
address, which is why it has to be a verified address or the noreply one. Proving who actually made a
commit requires signed commits (GPG or SSH).

Git does not validate configuration keys. I typed `user.mail` instead of `user.email` and Git stored it
without complaining. `git config list --show-scope` was useful to see exactly what was set and where:
`global` settings live in `~/.gitconfig`, `local` ones in the repository's `.git/config`.

With SSH key authentication, GitHub only stores the public key. When I connect, the server sends a
challenge that can only be answered with the private key, so the private key never leaves my machine.
SSH enforces this by refusing to use a private key that other users can read, which is why
`ssh-keygen` creates it with mode `600` inside a `700` directory, while the `.pub` file is `644`.

The first time I connected, SSH asked me to confirm GitHub's host key fingerprint. Once accepted, it is
stored in `~/.ssh/known_hosts` and SSH will warn me if it ever changes, which protects against
man-in-the-middle attacks.

`git commit --amend` does not edit a commit. It replaces it with a new one, which is why the hash changed.
That is safe before pushing, but after pushing it rewrites shared history and requires a force push.

### Troubleshooting: push asked for a username

`git push` prompted for a username, which should never happen with SSH authentication.
`git remote -v` showed that I had copied the HTTPS URL (`https://github.com/...`) instead of the SSH one
(`git@github.com:...`). I fixed it with:

```
git remote set-url origin git@github.com:cib3rx121/3tier-web-infra.git
```

## Step 1b: Running Nginx manually with docker run

Before using Docker Compose I wanted to understand what it does for me, so I ran Nginx by hand first.

### What I did

1. Started Nginx in the background, publishing host port 8080 to container port 80:

   ```
   docker run -d --name web -p 8080:80 nginx:1.27-alpine
   ```

2. Inspected it with `docker ps`, `docker logs web` and `docker exec -it web sh`.
3. Recreated the container with a bind mount, so Nginx serves a page from a folder on my machine:

   ```
   docker run -d --name web -p 8080:80 -v ~/Projetos/nginx_teste:/usr/share/nginx/html:ro nginx:1.27-alpine
   ```

### What I learned

**Pinned tags.** I used `nginx:1.27-alpine` instead of `latest`. `latest` changes whenever a new version
is released, so the same command could give me a different Nginx in a few months. Alpine is a minimal
distribution (musl and busybox, `sh` instead of `bash`), which keeps the image small and reduces the
attack surface.

**Published ports.** `-p 8080:80` maps host port 8080 to port 80 inside the container. `docker ps` showed
`0.0.0.0:8080->80/tcp`, meaning the port is open on every network interface, not just to my machine.
For local development `-p 127.0.0.1:8080:80` would limit it to localhost.

**Logs.** The official image sends Nginx's access and error logs to stdout and stderr, which is what
`docker logs` reads. The application does not manage log files; the platform collects the output.
The client IP in the access log was `172.17.0.1`, the gateway of Docker's default bridge network, not my
real address, because Docker NATs the traffic. This will matter once Nginx sits in front of Tomcat.
The 404 for `/favicon.ico` was just the browser asking for a tab icon. The error message ended with
`(2: No such file or directory)`, which is the plain `ENOENT` errno from the underlying C `open()` call.

**Processes inside the container.** `ps` showed only a handful of processes, because the container has
its own PID namespace:

- The Nginx master process runs as root and is PID 1. It needs root to bind port 80.
- The worker processes, which handle the requests, run as the unprivileged `nginx` user. There were 12,
  one per CPU thread (`worker_processes auto`).
- Nginx runs with `daemon off;`. A container lives as long as its PID 1, so if Nginx forked into the
  background as it would on a normal server, the container would stop immediately.

**Containers are disposable.** Ports and mounts are fixed when a container is created. To add a bind mount
I had to stop, remove and recreate the container; `docker update` only changes resource limits and the
restart policy. This is intentional: configuration lives in the command (later, the Compose file) and
data lives outside the container, so recreating it costs nothing. Changes made by hand inside a container
are lost when it is removed.

**Image vs. container.** An image is a read-only template, made of layers that are shared between images.
A container adds a thin writable layer on top (copy-on-write). Removing the container deletes that layer
but keeps the image, so the next `docker run` starts instantly from the local copy. An image name like
`nginx:1.27-alpine` is short for `docker.io/library/nginx:1.27-alpine`.

**Bind mounts.** A bind mount is not a copy and not a symlink: the kernel makes the same host directory
appear at another path inside the container's mount namespace. Editing `index.html` on the host was
visible immediately, without restarting anything. The mount also hides whatever the image had at that
path, which is why the image's default `50x.html` disappeared from `/usr/share/nginx/html`.

**Read-only mounts.** With `:ro`, `touch` inside the container failed with `Read-only file system`, even
as root. The restriction is enforced by the kernel at the mount level. Nginx only needs to read the
pages, so giving it write access to a host folder would break the principle of least privilege.

### Troubleshooting

**Typo in the image name.** I first typed `ngix` and got `pull access denied ... repository does not exist
or may require 'docker login'`. The registry gives the same answer whether a repository does not exist
or is private, so it does not leak which private repositories exist. The typo is also a reminder of
typosquatting: attackers publish images with names close to popular ones, so it is worth checking that
an image is an official one.

**Typo in the bind mount path.** I wrote `nginx_test` instead of `nginx_teste`. Docker did not report an
error; it created a new, empty `nginx_test` directory owned by root (the daemon runs as root) and mounted
that, so Nginx had nothing to serve. `--mount type=bind,source=...,target=...` is stricter and fails
if the source path does not exist. I could delete the root-owned empty directory without `sudo`
because removing a directory entry only needs write permission on the parent directory, which is mine.

**The browser kept showing the default page.** `curl http://localhost:8080` returned my page, and
`docker logs` showed no new request when I refreshed, so Firefox was answering from its cache. The default
page had an old `Last-Modified` date and no `Cache-Control` header, so the browser applied heuristic
caching and kept it. A hard refresh (Ctrl+Shift+R) fixed it. Lesson: test with `curl` first, since it
has no cache.

## Step 2: Running PostgreSQL in a container

The goal of this step was to run the database tier on its own and understand where its data lives.

### What I did

1. Started PostgreSQL without publishing any port:

   ```
   docker run -d --name db -e POSTGRES_DB=dbapp -e POSTGRES_PASSWORD=... postgres:17-alpine
   ```

2. Connected with the `psql` client that ships in the image, created a table and inserted a few rows:

   ```
   docker exec -it db psql -U postgres -d dbapp
   ```

3. Removed the container, created a new one with the same command, and found the table was gone.
4. Recreated the container with a named volume, inserted data again, removed and recreated the container,
   and confirmed the data was still there:

   ```
   docker run -d --name db -v pgdata:/var/lib/postgresql/data -e POSTGRES_DB=dbapp -e POSTGRES_PASSWORD=... postgres:17-alpine
   ```

5. Cleaned up the orphaned anonymous volumes with `docker volume prune`.

### What I learned

**Pin the major version of a database image.** A tag like `alpine3.25` pins the operating system but not
PostgreSQL, so it would move to the next major release on its own. PostgreSQL's on-disk format is not
compatible across major versions, so the new server would refuse to start on the old data, and upgrading
requires a migration (`pg_dump`/restore or `pg_upgrade`). `17-alpine` stays on 17 and still receives
the compatible 17.x patch releases.

**Configuration through environment variables.** The official image requires `POSTGRES_PASSWORD` and
refuses to start without it. `POSTGRES_USER` and `POSTGRES_DB` are optional. All of them are only used
when the data directory is empty: on later starts the log says `Database directory appears to contain a
database; Skipping initialization`, so changing the password variable does not change the password of an
existing database. Passwords given with `-e` are also visible in `docker inspect` and in the shell
history, which I will address in the Compose step.

**No published port.** PostgreSQL still listens on 5432 inside the container (`docker ps` shows `5432/tcp`
with no host mapping). `-p` only forwards a host port to the container. Nothing outside Docker needs to
reach the database: Tomcat will connect from another container on the same Docker network, and I can
use `docker exec` to run `psql` inside the container. Not publishing the port keeps it off my network.

**The first start runs twice.** The entrypoint runs `initdb` to create the data directory in
`/var/lib/postgresql/data`, starts a temporary server that only listens on the Unix socket to create the
database and run any scripts in `/docker-entrypoint-initdb.d/`, shuts it down, and then starts the real
server as PID 1. The line `database system is ready to accept connections` appears twice, and only the
second one means the database accepts network connections. Health checks should use `pg_isready`
instead of searching the logs.

**Local connections use trust authentication.** `initdb` warns that local connections (through the Unix
socket inside the container) are trusted, which is why `psql` did not ask for a password. TCP
connections, which the application will use, require one.

**Anonymous volumes.** After recreating the container, `docker volume ls` listed three volumes I never
created. `docker image inspect postgres:17-alpine` showed why: the image declares
`"Volumes": {"/var/lib/postgresql/data": {}}`, so Docker creates an anonymous volume for every new
container. `docker rm` does not delete anonymous volumes, so my table had not been destroyed; it was
sitting in an orphaned volume with a random name that the new container knew nothing about. That leaks
disk space (`docker volume prune` reclaimed 97 MB from three almost empty databases) and makes the data
hard to find.

**Named volumes.** With `-v pgdata:/var/lib/postgresql/data` the data lives in a volume that exists
independently of any container, so a new container mounts the same data. The syntax is the same as a
bind mount: a path (`/...` or `~/...`) means a bind mount to a folder I choose, a plain name means a
volume managed by Docker under `/var/lib/docker/volumes`. Images hold software and configuration that do
not change at runtime; volumes hold data that changes and must outlive the container. The database
schema can be created by init scripts, but the data itself belongs in a volume. `docker volume prune`
only removes anonymous volumes, so `pgdata` was safe.

**Clean shutdown and the WAL.** `docker stop` sends `SIGTERM`, PostgreSQL shuts down cleanly and the next
start logs `database system was shut down at ...`. After an unclean stop (`SIGKILL`, power loss) it would
log `database system was interrupted` and replay the Write-Ahead Log, where every change is recorded
before it is applied to the data files. That is how a committed transaction survives a crash. The
periodic `checkpoint starting: time` entries (every 5 minutes by default) flush changed pages to disk so
older WAL is no longer needed for recovery.

### Troubleshooting

**The container exited immediately.** My first attempt used `-e POSTGRES_DB:dbapp -e POSTGRES_PASSWORD:dbpass`,
with `:` instead of `=`. Without `=`, `-e NAME` means "copy this variable from my shell", and no variable
with that name existed, so nothing was passed. The container stopped with `Exited (1)` and
`docker logs db` showed `superuser password is not specified`. A failed container is not removed
automatically, so the name `db` was still taken until I ran `docker rm db`.

**`psql` seemed to hang.** The prompt changed from `dbapp=#` to `dbapp-#` when I forgot the `;`.
SQL statements end with a semicolon; `-` in the prompt means `psql` is waiting for the rest of the statement.

## Step 3: Describing the services with Docker Compose

After running each tier by hand, I moved both containers into a single `docker-compose.yml`. Every
`docker run` option has a direct equivalent in the file: the container name becomes a service name,
`-e` becomes `environment`, `-v` becomes `volumes` and `-p` becomes `ports`.

### What I did

1. Wrote a `docker-compose.yml` with a `db` service (PostgreSQL 17 with the named volume `pgdata`) and
   checked it with `docker compose config`.
2. Moved the database credentials into a `.env` file. I created `.gitignore` with `.env` in it before
   creating the file itself, so there was never a moment when Git could pick it up, and confirmed it with
   `git check-ignore -v .env`.
3. Recreated the database so it would use the new password, and tested authentication over the network.
4. Added a `web` service running Nginx, serving `nginx/html` from the repository through a read-only
   bind mount and publishing port 8080.
5. Checked from the `web` container that the `db` service can be reached by name.

### What I learned

**YAML is strict about whitespace.** A key and its value are separated by a colon followed by a space
(`image: postgres:17-alpine`); without the space the whole line is read as a single string. A colon inside
a value, as in `postgres:17-alpine` or `pgdata:/var/lib/postgresql/data`, is fine because no space
follows it. Lists use `- ` on separate lines, which is why `volumes: pgdata:/...` on one line failed with
`services.db.volumes must be a array`. Environment variables can be written either as a list
(`- NAME=value`) or as a map (`NAME: value`), but not as a mix of both. A key cannot appear twice at the
same level, and indentation should use two spaces per level and never tabs. Port mappings are quoted
because YAML 1.1 can read values like `22:22` as base-60 numbers.

**`docker compose config` shows what Compose actually understood.** It also revealed what Compose adds on
its own:

- a project name taken from the folder, `3tier-web-infra`, used as a prefix for everything it creates,
  so two projects with a `db` service do not collide;
- a `default` network for the project;
- full names such as `3tier-web-infra_pgdata` for volumes and `3tier-web-infra-db-1` for containers.
  The trailing number exists because a service can be scaled to several replicas.

Because the volume name changed, the Compose database started empty, and the old manual container and
its `pgdata` volume could be removed.

**Named volumes vs. bind mounts in Compose.** Only named volumes are declared under the top-level
`volumes:` key, because Docker creates and manages them. A bind mount points to a folder that already
exists. A relative path must start with `./`, otherwise Compose treats it as the name of a volume, and it
is resolved from the directory of the Compose file. That makes the repository self-contained: my first
version pointed at `~/Projetos/nginx_teste`, which only exists on my machine, so anyone cloning the
repository would have got an empty, root-owned folder in its place. The database uses a volume because
its data is written at runtime and does not belong in Git; Nginx uses a bind mount because the pages are
my files, versioned in the repository and only read by the container.

**Keeping secrets out of the repository.** Compose reads `.env` from the project directory and
substitutes `${NAME}` in the file. The braces make the end of the variable name unambiguous.
`${POSTGRES_PASSWORD:?Password not set in .env}` makes the variable mandatory: if it is missing or empty,
Compose refuses to start and prints my message instead of passing an empty value that PostgreSQL would
reject with a less helpful error. `docker compose config` prints the substituted values, including the
password; `--quiet` only validates the file and `--no-interpolate` shows it without substitution.

**Changing the password needs a fresh volume.** `POSTGRES_PASSWORD` is only applied when the data
directory is empty, so after moving to a new password in `.env` the existing database still had the old
one. Since it held no data, I ran `docker compose down -v`. Plain `down` removes containers and networks
but keeps volumes; `-v` also deletes the volumes and all their data, which is exactly what you do not
want on a real database.

**`pg_hba.conf` decides who needs a password.** I expected `psql -h localhost` to ask for a password, but it
did not. The rules in `pg_hba.conf` are evaluated from top to bottom and the first match wins. The image
trusts the Unix socket and also TCP connections from `127.0.0.1` and `::1`; only the final rule,
`host all all all scram-sha-256`, requires a password. Connecting to the container's own network address
(`psql -h $(hostname -i)`, which was `172.18.0.2`) matched that last rule: a wrong password was rejected
and the one from `.env` was accepted. This is the path the application will use.

**Compose is declarative.** When I added the `web` service and ran `docker compose up -d` again, only
the new container was created; `db` kept running untouched. Compose compares the desired state in the
file with what is running and only changes what differs.

**Service discovery through Docker's DNS.** From the `web` container, `ping db` and `nslookup db`
resolved the database to `172.18.0.2`. The answer came from `127.0.0.11`, a DNS server that Docker
provides inside each container on user-defined networks. It answers for service names and forwards
everything else to the host's resolver. It is a loopback address, not a private one: `127.0.0.0/8` never
leaves the machine (here, the container), while `10.0.0.0/8`, `172.16.0.0/12` and `192.168.0.0/16` are
the private ranges used by local networks, including Docker's own (`172.18.0.0/16` for this project,
`172.17.0.0/16` for the default bridge). Docker's default bridge network does not offer this name
resolution, which is one reason to let Compose create a network per project.

## Step 4: Packaging the Java app and running it on Tomcat

My background is C and Assembly, not Java, so the application code (`app/pom.xml` and a minimal
servlet) was written with the help of an AI assistant. My part was understanding how a Java web
application is built and deployed, writing the Dockerfile and adding the service to Compose.

### What I did

1. Wrote `app/Dockerfile` as a multi-stage build:

   ```dockerfile
   FROM maven:3.9-eclipse-temurin-21 AS build
   WORKDIR /build
   COPY pom.xml .
   COPY src ./src
   RUN mvn package
   FROM tomcat:11.0-jre21-temurin
   COPY --from=build /build/target/app.war /usr/local/tomcat/webapps/ROOT.war
   ```

2. Built the first stage on its own and checked the result with
   `docker run --rm app:build ls -la /build/target`.
3. Built the full image and tested it on its own with `docker run --rm -p 8081:8080 app:dev`, using
   8081 on the host because Nginx already holds 8080.
4. Added an `app` service to Compose with `build: ./app` and no published ports, and tested it from
   the Nginx container with `docker compose exec web wget -qO- http://app:8080/hello`.

### What I learned

**How a Java web application maps to what I know from C.** `javac` compiles `.java` sources into
`.class` files, which are bytecode for the JVM rather than machine code, so the same file runs on any
platform with a JVM. A `.jar` bundles classes like a library, and a `.war` (web archive) is a ZIP with
the whole web application in a layout Tomcat understands (`WEB-INF/classes/...`). Maven plays the role
of `make` plus a package manager: `pom.xml` describes the build and Maven downloads the dependencies.
A servlet has no `main()`. Tomcat is an HTTP server written in Java that loads the classes from the
`.war`, much like a C program loading a plugin with `dlopen()`, and calls the servlet's `doGet()` as a
callback for each request.

**`provided` dependencies.** The servlet API is needed to compile but Tomcat already ships it, so Maven
leaves it out of the `.war`, the same way you compile against libc headers without shipping libc.
That is why the whole `app.war` is under 3 KB.

**Multi-stage builds keep the toolchain out of the final image.** The first stage has the full JDK
(compiler and tools), Maven, the dependencies Maven downloaded into `~/.m2`, the source code and the
intermediate build output. Each `FROM` starts a new image from scratch, and only what is copied
explicitly with `COPY --from=build` crosses over, here just the `.war`. The final image has only the
JRE (the runtime, without the compiler), Tomcat and the application, so it is much smaller and contains
less software that could have vulnerabilities. It is the same idea as compiling a C program on a build
machine and shipping only the binary. `--from=build` refers to the stage named in `AS build`, not to an
image tag; only the last stage gets the tag passed to `-t`, while earlier stages stay in the build cache.

**Build cache and layer order.** The second build took 1 second instead of 105, with every step marked
`CACHED`. Each instruction produces a layer, and Docker reuses it when the instruction and its inputs
(for `COPY`, the checksum of the files) have not changed. Once one step changes, every step after it
runs again. With my current Dockerfile, editing a single line of Java invalidates `COPY src`, so
`mvn package` runs again and re-downloads all dependencies. Copying `pom.xml` first and running
`mvn dependency:go-offline` before copying `src` would keep the dependencies cached until `pom.xml`
changes. The general rule is to put what changes rarely before what changes often. Compose uses the
same BuildKit cache, so `docker compose up --build` was also fully cached.

**Images have a default command.** Running `docker run app:build` with no command started `mvn` with
no arguments, which failed with `No goals have been specified`, because the image inherits `CMD` from
the Maven base image. Anything after the image name replaces that command. The final image inherits
`catalina.sh run` from the Tomcat image, so it needs no `CMD` of its own. `--rm` removes the container
as soon as it exits, which is handy for one-off commands.

**Context paths.** Tomcat uses the file name in `webapps/` as the URL path: `app.war` is served under
`/app/` and `ROOT.war` at `/`. I tested both: with `ROOT.war`, `/hello` returned 200 and `/app/hello`
returned 404. The location of `webapps/` comes from the image's `CATALINA_HOME`, which is
`/usr/local/tomcat`.

**Reading Tomcat's startup log.** The log shows the HTTP connector (`http-nio-8080`) starting, the
deployment of `ROOT.war` and the total startup time, which was under a second.

**The 404 page leaks the server version.** Tomcat's default error page ends with
`Apache Tomcat/11.0.30`, which tells an attacker exactly which vulnerabilities to look for. This is the
same problem `server_tokens off` solves in Nginx, and I will deal with it in the hardening step.

**The application tier stays private.** In Compose the `app` service has no `ports:` entry, so
`docker compose ps` shows `8080/tcp` with no host mapping and the service cannot be reached from my
machine. Nginx reaches it as `app:8080` through Docker's DNS, which is how it will forward requests once
it becomes the reverse proxy.

### Troubleshooting

**`docker build` requires 1 argument.** I forgot the trailing `.`, the build context. It is the folder
whose files `COPY` can use, and the error is reported by `docker buildx build` because `docker build`
runs on BuildKit.

**`COPY scr ./src` failed.** A typo in the source path. Unlike `-v` with a missing host folder, `COPY`
fails immediately when the source does not exist, which is the behaviour I want.

**No `target/` folder on my machine.** Running `ls` in `app/` showed no build output, because the build
happened inside the image. To inspect it I had to run `ls` in a container created from the image.

## Step 5: Connecting the application to PostgreSQL

The goal of this step was to have the application read and write data in the database, with all the
connection details handled as infrastructure configuration rather than in the code.

As in step 4, the Java code (`NotesServlet`, `HealthServlet` and the extra dependency in `pom.xml`) was
written with the help of an AI assistant. I wrote the database init script and the driver setup in the
Dockerfile, and wrote the Tomcat connection pool configuration with guidance. The `CATALINA_OPTS` and
`COPY` lines for that configuration in the Dockerfile, and the `environment` block of the `app` service,
were added by the assistant at my request, after it explained what each line does.

### What I did

1. Created `db/init/01-schema.sql`, which creates the `notes` table and inserts two rows, and mounted
   `./db/init` read-only at `/docker-entrypoint-initdb.d` in the `db` service. Then I recreated the
   database with `docker compose down -v` so the script would run.
2. Added the PostgreSQL JDBC driver to the Tomcat image: `mvn dependency:copy` downloads
   `org.postgresql:postgresql:42.7.15` in the build stage, and it is copied into `/usr/local/tomcat/lib/`.
3. Wrote `app/tomcat/ROOT.xml`, which defines a connection pool named `jdbc/appdb` with `${...}`
   placeholders instead of real values, and copied it to `/usr/local/tomcat/conf/Catalina/localhost/`.
4. Enabled environment variable substitution in Tomcat through `CATALINA_OPTS`, and passed
   `DB_HOST`, `DB_NAME`, `DB_USER` and `DB_PASSWORD` to the `app` service from the same `.env` file the
   database uses.
5. Tested reading, writing and recovery from a database outage.

### What I learned

**A connection pool managed by Tomcat.** Opening a database connection is expensive (network round
trips and authentication), so a pool keeps a few connections open and lends them out. The application
asks Tomcat for the pool by name (`@Resource(name = "jdbc/appdb")`, a JNDI lookup) and knows nothing about
where the database is or how to log in. When the code "closes" a pooled connection, it is returned to the
pool rather than disconnected. Everything about the connection (host, credentials, pool size, driver)
lives in Tomcat's configuration, which makes it an infrastructure concern. `maxTotal` caps the number of
open connections, `maxIdle` the number kept waiting, and `maxWaitMillis` how long a request waits for a
free connection before failing.

**Initialising the schema automatically.** The PostgreSQL entrypoint runs the `.sql` files in
`/docker-entrypoint-initdb.d` in alphabetical order on the first start, which is why the file is named
`01-schema.sql`. Like the `POSTGRES_*` variables, the scripts only run when the data volume is empty:
the log changed from `ignoring /docker-entrypoint-initdb.d/*` to
`running /docker-entrypoint-initdb.d/01-schema.sql` only after `down -v`. Anyone who clones the
repository now gets the table without running anything by hand. I added `NOT NULL` to the `text` column
so the database enforces the rule as well as the application.

**Where the JDBC driver goes.** The JDBC driver is the library that speaks PostgreSQL's network protocol,
the equivalent of `libpq` in C. Because the pool is created by Tomcat, not by the application, the
driver has to be in Tomcat's own `lib/` folder; inside the `.war` Tomcat would not see it. I pinned the
version and checked the vulnerability information on Maven Central before choosing it. The
`dependency:copy` step sits before `COPY src` so the driver stays cached when only the code changes.

**Layer order in the final stage.** The second stage goes from what changes least to what changes most:
the `CATALINA_OPTS` setting, the driver, the pool configuration, and finally the `.war`, which changes
with every code edit.

**Keeping credentials out of the configuration file.** `ROOT.xml` only contains placeholders such as
`${DB_PASSWORD}`, so it can be committed. Tomcat does not read environment variables in its XML files by
default; the JVM option
`-Dorg.apache.tomcat.util.digester.PROPERTY_SOURCE=org.apache.tomcat.util.digester.EnvironmentPropertySource`,
set through `CATALINA_OPTS` in the image, turns that on. The password is written in one place only and
flows through the stack:

```
.env -> docker-compose.yml -> DB_PASSWORD in the app container -> ROOT.xml -> connection pool -> PostgreSQL
```

**There are several "names" involved.** `app` is the Compose service and the file Maven produces.
`ROOT` is the application's name for Tomcat, because the file is deployed as `ROOT.war`, and that is why
its configuration file must be called `ROOT.xml`. `jdbc/appdb` is the name of the pool, and it has to
match between the `Resource` in `ROOT.xml` and the `@Resource` in the code.

**Reading a Java stack trace.** It works like a backtrace in `gdb`: the `at ...` lines are the call stack,
with the deepest call on top, and `Caused by:` at the bottom is the root cause, so that is where to start.
The only line from my own code was `NotesServlet.doGet(NotesServlet.java:46)`, the call to
`getConnection()`. Following the errors step by step showed the configuration taking shape:

| Stage                         | Root cause in the log                     |
|-------------------------------|-------------------------------------------|
| No driver, no configuration   | `java.sql.SQLException: No suitable driver` |
| Driver added, no configuration | `java.lang.NullPointerException: url`     |
| Driver and configuration      | none: `/health` returned `OK`             |

The first error was not what I expected. Before I configured anything, Tomcat saw the `@Resource`
annotation and created an empty pool on its own, with no URL and no driver, so the failure came from the
pool rather than from a missing resource.

**Failing safely and recovering.** When the database is unreachable, the application logs the full error
and returns a plain 503 without internal details. With the database stopped, `/health` returned 503; after
`docker compose start db` it returned `OK` again without restarting Tomcat, because the pool discards dead
connections and opens new ones. This is the difference between startup order, which `depends_on` can
handle, and availability, which the application has to handle itself. Stopping and starting the database
container also kept the data, since it lives in the volume.

### Troubleshooting

**Mistakes in the first version of the init setup.** My first `01-schema.sql` had only `CREATE TABLE notes`,
without columns or the closing `;`, and I had mounted `./db/init` in the `web` service instead of `db`.
Only the PostgreSQL entrypoint reads that folder, so the mount belongs to the database service.

**A stray `=` in `ROOT.xml`.** I left an extra `=` after `name="jdbc/appdb"`, which would have made the XML
invalid and stopped Tomcat from loading the pool. Attributes must be written as `name="value"`.

**Typos in commands.** Running `wget` with no arguments printed BusyBox's help, and a mistyped
`wgetdocker` failed with `executable file not found in $PATH`, because `docker compose exec` tries to run
the given name as a program inside the container.

## Step 6: Putting Nginx in front of Tomcat as a reverse proxy

The goal of this step was to make Nginx the single entry point: it serves static content itself and
forwards dynamic requests to Tomcat, while Tomcat still learns who the real client is.

I wrote the first version of the Nginx configuration (`server`, `listen`, a `location /` with
`proxy_pass`) and the `proxy_set_header` lines. At my request, the AI assistant added the `location = /`
block for the static page and the `RemoteIpValve` in `ROOT.xml`, after explaining how each works, and
extended the Java `/hello` endpoint to show the client address. It also wrote the landing page
(`nginx/html/index.html`).

### What I did

1. Looked at the image's default `/etc/nginx/conf.d/default.conf` to understand `server`, `listen`,
   `location`, `root`, `index` and `error_page`.
2. Wrote `nginx/conf.d/default.conf` and mounted it read-only over the default file in the `web` service.
3. Served the static `index.html` at `/` from Nginx and forwarded everything else to `app:8080`.
4. Added the standard proxy headers so Tomcat receives the original host, client address and protocol.
5. Configured Tomcat's `RemoteIpValve` to trust those headers when they come from the proxy.

The final configuration:

```nginx
server {
    listen 80;

    location = / {
        root /usr/share/nginx/html;
        try_files /index.html =404;
    }

    location / {
        proxy_pass http://app:8080;
        proxy_set_header Host $http_host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
```

### What I learned

**Nginx configuration is made of nested contexts.** Every directive ends with `;` and is only valid in
certain blocks. `proxy_pass` belongs inside a `location`, because Nginx needs to know which paths it
applies to; putting it directly in `server` stopped Nginx with
`[emerg] "proxy_pass" directive is not allowed here`. `nginx -t` checks the configuration before it is
used, so I run it after every change.

**How Nginx maps a request to a file.** `root` is prepended to the request path, so `/images/logo.png`
becomes `/usr/share/nginx/html/images/logo.png`. `index` only applies when the request is for a directory,
and it works through an internal redirect: `/` becomes `/index.html`, which is matched against the
locations again.

**Choosing a location.** An exact match (`location = /`) always wins over a prefix match (`location /`),
regardless of the order in the file. That lets `/` be served by Nginx while `/notes`, `/health` and
anything else go to Tomcat. Inside `location = /` I used `try_files /index.html =404` instead of `index`:
the internal redirect made by `index` would produce `/index.html`, which matches `location /` and would
have been sent to Tomcat. `try_files` serves the file directly. The responses show who answered: the
static page has a `Last-Modified` header, which Nginx adds when it serves a file from disk.

**`proxy_pass` uses Docker's DNS.** `http://app:8080` is the Compose service name and Tomcat's port inside
the network. Two different "8080"s are involved: the host port published by `ports: "8080:80"`, which
leads to Nginx's port 80, and Tomcat's own port 8080 inside the network. They only share a number by
coincidence. `curl localhost:80` failed because nothing is published on the host's port 80.

**Checking what is actually exposed.** `ss -tulpn` on the host showed that the only port Docker opened was
8080, held by `docker-proxy`, the process that forwards host traffic to the container. Neither Tomcat's
8080 nor PostgreSQL's 5432 appears, so they cannot be reached from my network.

**Version disclosure.** A request for `/`, before Nginx served it, returned Tomcat's 404 page with
`Apache Tomcat/11.0.30` in the body and `Server: nginx/1.27.5` in the headers, revealing the exact
version of both tiers in a single response. Both will be hidden in the hardening step.

**A reverse proxy hides the client from the backend.** Tomcat's access log and `request.getRemoteAddr()`
showed the Nginx container's address for every request, the same way Nginx itself had seen Docker's
gateway in step 1b. The fix has two halves:

- Nginx adds headers describing the original request: `Host` (the host and port the browser asked for,
  instead of `app:8080`), `X-Real-IP`, `X-Forwarded-For` (a list to which each proxy appends the address it
  received the request from, via `$proxy_add_x_forwarded_for`) and `X-Forwarded-Proto` (`http` or `https`,
  which will matter once Nginx terminates TLS).
- Tomcat's `RemoteIpValve` replaces the client address and protocol with the values from those headers,
  but only when the request comes from a trusted proxy. By default `internalProxies` covers the private
  ranges, which include the Docker network. A request from anywhere else with a forged `X-Forwarded-For`
  is ignored, otherwise any client could claim to be any address.

The `/hello` endpoint showed each stage:

| Stage                  | Client IP seen by Tomcat | `X-Forwarded-For` |
|------------------------|--------------------------|-------------------|
| Proxy only             | `172.18.0.2` (Nginx)     | `null`            |
| Headers added in Nginx | `172.18.0.2` (Nginx)     | `172.18.0.1`      |
| `RemoteIpValve` added  | `172.18.0.1`             | `172.18.0.1`      |

`172.18.0.1` is the gateway of the Docker network, because `docker-proxy` NATs the traffic; on a real
server it would be the client's public address.

**Container IP addresses are not stable.** After rebooting, `172.18.0.2` belonged to the Nginx container,
whereas earlier it had been the database: containers get addresses in the order they start. That is why
every reference in the configuration uses service names, never IP addresses.

### Troubleshooting

**A missing `$`.** I first wrote `proxy_set_header X-Real-IP remote_addr;`. Without `$` Nginx sends the
literal text `remote_addr`, and `nginx -t` does not complain because the value is syntactically valid.
Only testing the result reveals this kind of mistake.

**The IPv6 script could not modify the config.** With my file mounted read-only, the image's
`10-listen-on-ipv6-by-default.sh` logged `can not modify /etc/nginx/conf.d/default.conf (read-only file
system?)`. This is informational: the script normally edits the default file to add an IPv6 listener,
and now the configuration is entirely mine.

**Tabs in configuration files.** Some lines were indented with tabs and others with spaces, which looks
aligned in one editor and misaligned in another, including on GitHub. Setting `expandtab` in Neovim makes
the Tab key insert spaces.

## Step 7: Hardening

The stack works, but several defaults are convenient rather than safe. This step tightens them one at a
time, testing each change before moving on to the next.

### Hiding server versions

Steps 4 and 6 showed that a single error response revealed the exact version of both servers:
`Server: nginx/1.27.5` in the headers and `Apache Tomcat/11.0.30` in the body. Knowing the exact
version tells an attacker which published vulnerabilities to try, so neither should be visible.

I added `server_tokens off;` to the Nginx configuration. At my request, the AI assistant extracted
Tomcat's default `server.xml` from the image, added the `ErrorReportValve` and the `COPY` line in the
Dockerfile, after explaining where the valve belongs and why. I rebuilt the stack and tested it.

#### What I did

1. Added `server_tokens off;` to the `server` block in `nginx/conf.d/default.conf`, right after `listen`.
2. Copied the image's original configuration into the repository with
   `docker run --rm tomcat:11.0-jre21-temurin cat /usr/local/tomcat/conf/server.xml > app/tomcat/server.xml`.
3. Added an `ErrorReportValve` to the `<Host>` block of that file:

   ```xml
   <Valve className="org.apache.catalina.valves.ErrorReportValve"
          showReport="false"
          showServerInfo="false" />
   ```

4. Copied the file over the default one in the Dockerfile, as the first step of the final stage.
5. Rebuilt with `docker compose up -d --build` and checked `curl -i http://localhost:8080/naoexiste`.

#### What I learned

**Directives are inherited.** In the `server` block, `server_tokens` applies to every `location` inside
it: the static page and the responses proxied from Tomcat. Put inside a single `location`, it would have
left the other one still advertising the version. With the directive off, the header becomes just
`Server: nginx`, and Nginx's own error pages lose the version too.

**Each tier leaks in its own way.** Tomcat 11 no longer sends a `Server` header, so the header in the
responses was entirely Nginx's. Tomcat's version was in the body of its error pages, which are generated
by the `ErrorReportValve`. `showServerInfo="false"` removes the name and version, and `showReport="false"`
also removes the error description, leaving only the status code and its message. Hiding the version
only in Nginx would not have been enough, because Nginx passes Tomcat's error pages through unchanged.

**Where a valve goes depends on its scope.** The `RemoteIpValve` from step 6 lives in `ROOT.xml`,
the application's context. The error report valve is configured on the `<Host>` in `server.xml`, so it
covers every request to the host, including those that do not match any application.

**Owning a copied configuration file.** To change one element I had to bring the whole `server.xml` into
the repository. From now on that copy is mine: if a future Tomcat image changes its default `server.xml`,
my copy will not get those changes. The image tag is pinned to `11.0`, which reduces the risk, but the
file should be compared with the image's version when Tomcat is upgraded.

**This is not real protection on its own.** Hiding versions only removes an easy hint. An attacker can
still try the known vulnerabilities blindly, so the real defence is keeping the images up to date. It is
still worth doing, because it costs nothing and makes automated scanning less effective.

#### Worth knowing

**Single-file bind mounts and editors.** I did not run into this, but it is a common trap. `default.conf` is mounted on its own, as a single file. Some
editors save by writing a new file and renaming it over the old one, which gives it a new inode, while
the container keeps seeing the old one. Restarting the container with `docker compose restart web`
picks up the change in any case.

### Separating the networks

Until now all three containers shared the project's `default` network, so every container could reach
every other one. A quick test showed the problem:

```
$ docker compose exec web nc -zv db 5432
db (172.18.0.4:5432) open
```

Nginx has no reason to talk to the database. It is also the only container exposed to the outside, so
if it were ever compromised, it would give an attacker a direct path to PostgreSQL.

I wrote the network configuration myself, with guidance on the design.

#### What I did

1. Declared two networks at the top level of `docker-compose.yml`, making `backend` internal:

   ```yaml
   networks:
     frontend:

     backend:
       internal: true
   ```

2. Connected each service only to the networks it needs:

   | Service | `frontend` | `backend` |
   |---------|:----------:|:---------:|
   | `web`   | yes        | no        |
   | `app`   | yes        | yes       |
   | `db`    | no         | yes       |

3. Recreated the stack and tested the isolation.

#### What I learned

**Choosing which service bridges the networks.** My first idea was to put Nginx on both networks and the
application and database on `backend`. That would have put Nginx back on the same network as the
database, which is exactly what this step removes. The bridge should be the component that genuinely
needs both sides: Tomcat receives requests from Nginx and stores data in PostgreSQL, while Nginx never
talks to the database. The most exposed tier should also be the one with the fewest connections.

**Being on two networks does not route between them.** A container is not a router, so Docker does not
forward traffic from `frontend` to `backend` through Tomcat. Reaching the database from Nginx would
require first running code inside the Tomcat container.

**Networks and published ports are separate mechanisms.** Being on a network decides which containers can
talk to each other. Being reachable from the host depends only on `ports:`. Tomcat is on both networks
but has no `ports:` entry, so it is still invisible from outside Docker.

**What `internal: true` does.** An internal network has no gateway, so containers that are only on it
cannot reach the internet, and nothing outside Docker can reach them. The `frontend` network cannot be
internal, because the traffic from the published port 8080 arrives through it. A side effect is that
Tomcat, being on `frontend`, can still open outgoing connections to the internet. Blocking that would
need egress filtering, which is beyond the scope of this project.

**What the tests showed.**

| Test | Result | Meaning |
|------|--------|---------|
| `web`: `nc -zv db 5432` | `nc: bad address 'db'` | Nginx cannot even resolve the name |
| `db`: `ping 1.1.1.1` | `Network unreachable` | The internal network has no route out |
| `app`: `getent hosts db` | `172.20.0.3 db` | The bridge still works |
| `curl localhost:8080/health` | `OK` | The whole stack works end to end |

The `nc` test did not time out: Docker's DNS only answers for containers that share a network with the
one asking, so for Nginx the name `db` simply does not exist anymore. The `ping` failed immediately
because a container that is only on an internal network has no default route, so the kernel refuses to
send the packet.

**Declaring a network does nothing by itself.** Compose only creates a network once a service uses it,
and as soon as a service lists its own `networks:`, it is no longer connected to `default`. That is why
the key had to be added to all three services at once.

#### Troubleshooting

**Nginx exited on startup.** After recreating the stack, the `web` container stopped with
`[emerg] host not found in upstream "app"`. The output of `up` showed why: `web` started at 0.5 s and
`app` at 0.8 s. Nginx resolves the names in `proxy_pass` when it starts, and since the `app` container
did not exist yet, Docker's DNS had no answer. It had worked before only because the containers happened
to start in a favourable order: Compose does not guarantee any startup order unless it is told with
`depends_on`, which is the next part of this step. Running `docker compose up -d` again started Nginx,
since Tomcat was already running.

**An orphaned network.** `docker network ls` still showed `3tier-web-infra_default` after
`docker compose down`. `down` only removes the networks described in the current file, and `default` was
no longer there, so Compose left it behind. It had no containers attached, so I removed it with
`docker network rm`. Running `down` before editing the file would have removed it.

### Health checks and startup order

The network step had just shown the problem: Nginx exited on startup with
`host not found in upstream "app"` because it started before Tomcat. Compose does not guarantee any
startup order unless it is told, and even then "started" is not the same as "ready".

I wrote the health check for the database and the dependency of `web` on `app`. At my request, the AI
assistant wrote the health check and dependency for `app`, after explaining each option, and I applied
and tested the changes.

#### What I did

1. Added a health check to `db` that uses `pg_isready`:

   ```yaml
   healthcheck:
     test: ["CMD-SHELL", "pg_isready -U postgres -d ${POSTGRES_DB}"]
     interval: 5s
     timeout: 3s
     retries: 5
   ```

2. Added a health check to `app` that calls the application's own `/health` endpoint, and made it wait
   for a healthy database:

   ```yaml
   healthcheck:
     test: ["CMD-SHELL", "curl -fs http://localhost:8080/health"]
     interval: 5s
     timeout: 3s
     retries: 5
     start_period: 20s

   depends_on:
     db:
       condition: service_healthy
   ```

3. Made `web` wait for a healthy `app` with the same `depends_on` form.
4. Recreated the stack from scratch with `docker compose down` and `docker compose up -d`.

#### What I learned

**A health check is just an exit code.** Docker periodically runs the `test` command inside the
container. Exit code 0 means healthy and anything else counts as a failure, the same convention as `$?`
in the shell. After `retries` consecutive failures the container is marked `unhealthy`. The command runs
inside the container, so it can only use tools installed there. I checked first: the PostgreSQL image has
`pg_isready`, the Tomcat image (based on Ubuntu) has `curl`, and the Nginx image has BusyBox's `wget`.

**`curl` succeeds on error pages unless told otherwise.** By default `curl` exits with 0 whenever it gets
a response, even a 503, so Docker would consider Tomcat healthy with the database down. `-f` (`--fail`)
makes it exit with an error for HTTP codes of 400 and above. Tested inside the container against a
missing page: exit code 0 without `-f`, 22 with it.

**What "healthy" means for each tier.** For the database, `pg_isready` checks that the server accepts
connections. For Tomcat, `/health` returns 200 only if a connection from the pool is valid, so a healthy
`app` means Tomcat is running and can reach PostgreSQL. That is a more useful definition than "the
process is running".

**`start_period` is a grace period.** Failures during the first 20 seconds do not count towards
`retries`, which gives the JVM and Tomcat time to start. If the check passes earlier, the container
becomes healthy straight away instead of waiting for the full period.

**Short and long forms of `depends_on`.** The short form (`depends_on: [db]`) only waits for the other
container to start. PostgreSQL needs a few seconds after starting before it accepts connections (the
two-phase initialisation from step 2), so that would not be enough. The long form with
`condition: service_healthy` waits for the health check to pass.

**Dependencies chain.** `web` only depends on `app`, not on `db`. Tomcat cannot become healthy until the
database is ready, so waiting for `app` already implies waiting for `db`. Listing `db` under `web` as
well would add nothing, and it would suggest that Nginx talks to the database, right after separating the
networks so that it cannot.

The start times of the containers show the chain working:

```
db   12:46:03
app  12:46:09   (waited for db to be healthy)
web  12:46:14   (waited for app to be healthy)
```

**The Compose model is still declarative.** When I added the health check to `db` and ran
`docker compose up -d`, only `db` was recreated. `web` and `app` stayed `Running` because their
definitions had not changed, and Tomcat survived the database being recreated because its connection pool
replaced the dead connections.

**`depends_on` only matters at startup.** It decides the order in which containers are created. It does
nothing if the database goes down later; that is handled by the application itself (step 5) and, for
crashed containers, by a restart policy, which is the next part of this step.

#### Troubleshooting

**A container that "disappeared".** After adding the health check to `app` but not yet the dependency to
`web`, `docker compose ps` listed only `db` and `app`. Without `-a` it hides stopped containers, and
`docker compose ps -a` showed `web` as `Exited (1)`, for the same startup-order reason as before.

### Restart policy

By default a container that exits stays stopped, as the `web` container did with `Exited (1)` until I
started it by hand. A restart policy tells the Docker daemon what to do when a container's main process
ends.

Once I understood the options, I asked the AI assistant to add the line to the three services, then
applied and tested it myself.

#### What I did

1. Added `restart: unless-stopped` to `db`, `web` and `app`, right after `image:` or `build:`.
2. Made Nginx exit from inside with `docker compose exec web nginx -s stop` and checked that the
   container came back on its own, with `RestartCount` at 1.
3. Stopped it with `docker compose stop web` and checked that, this time, it stayed stopped.

#### What I learned

**The four policies.**

| Policy | Restarts the container |
|--------|------------------------|
| `"no"` | never (the default) |
| `on-failure` | only when it exits with a non-zero code |
| `always` | whenever it exits, and when the daemon starts |
| `unless-stopped` | like `always`, except after it was stopped by hand |

The difference between `always` and `unless-stopped` only shows after a reboot: a container I stopped on
purpose stays stopped with `unless-stopped`, but comes back with `always`. That is why `unless-stopped` is
the usual choice.

**The daemon restarts containers, not Compose.** When the machine boots, `dockerd` (enabled at boot in
step 1a) brings the containers back by itself, without anyone running `docker compose up`, and in that case
`depends_on` is not applied. Nginx may start before Tomcat, fail and be restarted until Tomcat is ready, so
the restart policy also covers the startup-order problem in that situation.

**Docker does not restart unhealthy containers.** The policy only reacts when the main process exits. A
Tomcat that hangs but stays alive is marked `unhealthy` and keeps running. Replacing unhealthy containers is
the job of an orchestrator such as Kubernetes or Docker Swarm.

**Backoff between attempts.** If a container keeps failing, Docker waits longer between each restart,
doubling the delay, so a crash loop does not overload the machine.

**A manual start resets the counter.** After `docker compose start web`, `docker inspect` showed
`RestartCount` back at 0, so the counter only reflects restarts made by the policy since the last manual
start.

### Running Tomcat as a non-root user

The official Tomcat image does not set a user (`docker image inspect` shows `User=""`), so Tomcat was
running as root:

```
$ docker compose exec app id
uid=0(root) gid=0(root) groups=0(root)
```

At my request, the AI assistant made the changes step by step, explaining each one and showing it to me
before I rebuilt and tested the image.

#### What I did

1. Created a system user in the final stage of the Dockerfile and switched to it at the end:

   ```dockerfile
   RUN useradd --system --no-create-home --shell /usr/sbin/nologin tomcat
   ...
   USER tomcat
   ```

2. Rebuilt the image and watched the deployment fail (see Troubleshooting).
3. Changed the `<Host>` in `server.xml` to `unpackWARs="false" autoDeploy="false"`, so Tomcat runs the
   application directly from the `.war` and never needs to write to `webapps/`.
4. Rebuilt again and checked the user, the permissions and the application.

#### What I learned

**Why root in a container matters.** Without user namespaces, UID 0 inside the container is the same
UID 0 as on the host. A vulnerability in the application would give an attacker code execution as root
inside the container, and with a container escape (a kernel bug or a careless mount) root on the host.
Root inside the container can also change everything in it: the configuration, the driver and the
application itself. Tomcat does not need any of that, and it listens on 8080, so it does not need root to
bind a privileged port either, unlike the Nginx master process on port 80.

**The user for a service.** `--system` creates an account with a low UID and no password ageing, the kind
used for services rather than people. `--no-create-home` skips the home directory, and
`--shell /usr/sbin/nologin` refuses any login with the account. The `RUN` sits near the top of the final
stage, because it never changes and stays cached.

**`USER` only affects what comes after it.** The `COPY` steps before it still run as root, so the files
they create stay owned by root and read-only for Tomcat. The process the container runs
(`catalina.sh run`) starts as `tomcat`.

**Where Tomcat actually needs to write.** The image had already prepared `logs/`, `temp/` and `work/`
with mode `1777` (writable by everyone, with the sticky bit, like `/tmp`) for running as another user.
`conf/`, `lib/`, `bin/` and `webapps/` are owned by root and should stay that way.

**Not unpacking the `.war` is the least-privilege fix.** The alternative was to give `tomcat` write access
to `webapps/` with `chown`. With `autoDeploy="true"`, though, Tomcat deploys any `.war` that appears in that
folder, so an attacker able to write a file there could run their own application. Running from the
packed `.war` keeps the application files read-only. `autoDeploy="false"` fits a container anyway: the
application is fixed in the image and is changed by building a new image, not by copying files into a
running container.

**What the tests showed.**

| Test | Result |
|------|--------|
| `id` | `uid=999(tomcat)` |
| `ls webapps` | only `ROOT.war`, no unpacked `ROOT/` folder |
| `touch /usr/local/tomcat/conf/teste` | `Permission denied` |
| `curl localhost:8080/notes` | the notes, as before |

#### Troubleshooting

**Tomcat started without the application.** After adding only `useradd` and `USER`, `docker compose up`
failed with `dependency failed to start: container 3tier-web-infra-app-1 is unhealthy`. The root cause
in the log was:

```
SEVERE ... Exception fixing docBase for context []
java.io.IOException: Unable to create the directory [/usr/local/tomcat/webapps/ROOT]
```

By default Tomcat unpacks `ROOT.war` into `webapps/ROOT/`, and the `tomcat` user cannot create folders in
a directory owned by root. The interesting part is that the log still ended with
`Server startup in [1030] milliseconds`: the process was alive, but the application did not exist, so
`/health` returned 404. The health check caught it because it tests the application rather than the
process: `curl -f` failed, the container became `unhealthy`, and Compose refused to go on.

### A least-privilege database user

Tomcat was connecting to PostgreSQL as `postgres`, a superuser. Through any flaw in the application, such
as an SQL injection, an attacker would inherit everything that role can do: read or drop any table,
create roles, and even run operating system commands in the database container with `COPY ... PROGRAM`.

At my request, the AI assistant made the changes step by step and showed me each one to review. It
tested the init script in a throwaway PostgreSQL container first. I chose the password, recreated the
database and ran the tests.

#### What I did

1. Listed what the application actually needs:

   | The application | Privilege |
   |-----------------|-----------|
   | connects to `dbapp` | `CONNECT` on the database |
   | sees the tables in `public` | `USAGE` on the schema |
   | lists notes (`GET /notes`) | `SELECT` on `notes` |
   | adds notes (`POST /notes`) | `INSERT` on `notes` |
   | gets the next `id` (`SERIAL`) | `USAGE` on the sequence `notes_id_seq` |

   Nothing else: no `UPDATE`, no `DELETE`, no creating or dropping tables. The table still belongs to
   `postgres`.

2. Added `APP_DB_USER` and `APP_DB_PASSWORD` to `.env` and `.env.example`, with a password different from
   the superuser's, so that one leaking does not expose the other.
3. Wrote `db/init/02-app-user.sh`, which creates the role and grants exactly those privileges. It runs
   after `01-schema.sql` because the entrypoint runs the scripts in alphabetical order, so the table
   already exists.
4. Passed the new variables to `db` (for the script) and pointed `DB_USER` and `DB_PASSWORD` of `app` at
   them. `ROOT.xml` and the Java code did not change, since they already used `${DB_USER}` and
   `${DB_PASSWORD}`.
5. Recreated the database with `docker compose down -v` so the init scripts would run again.

#### What I learned

**Why a shell script and not SQL.** A `.sql` file cannot read environment variables, and the password
must not be written in the repository. The entrypoint also runs `.sh` files from
`/docker-entrypoint-initdb.d`: it executes them if they are executable and sources them otherwise. I made
the script executable, so it runs in its own process; Git stores that permission bit.

**Passing values safely to `psql`.** The SQL is sent through a heredoc, `<<'EOSQL'`. The quotes stop the
shell from expanding anything inside it. The values go in as psql variables instead (`-v app_user=...`):
`:"app_user"` is inserted as a quoted identifier and `:'app_password'` as a quoted, escaped string, so a
password containing a quote cannot break the statement or inject SQL. The script was tested on purpose
with the password `it's-a-test`.

**Failing early.** `set -eu` stops the script at the first failed command or at an undefined variable,
instead of carrying on with an empty value. `-v ON_ERROR_STOP=1` does the same inside `psql`, which by
default continues after a failed statement. In Compose, every new variable uses `${...:?message}`, so a
missing value stops the stack instead of creating a role with an empty password.

**The application no longer knows the superuser's password.** Before, anyone controlling the Tomcat
container could read it with `env`. Now it only holds the credentials of a role that can read and add
notes.

**Changing the password later.** Like `POSTGRES_PASSWORD`, `APP_DB_PASSWORD` is only applied when the
volume is empty. Changing it in `.env` afterwards would break the connection, because the role in the
database would keep the old one. It has to be changed in both places: `ALTER ROLE appuser PASSWORD '...'`
in `psql`, then `docker compose up -d app` so Compose recreates the container with the new value. In
`.env`, `$` starts a variable even there, and `#` after a space starts a comment, so both are best avoided
in passwords unless the value is single-quoted.

**What the tests showed.**

| Test | Result |
|------|--------|
| `\du` | `appuser` with no attributes, next to the `postgres` superuser |
| `pg_stat_activity` | the pool connected as `appuser` from the `app` container's address |
| `POST /notes` | `Note added` (201): `INSERT` and the sequence work |
| `SELECT * FROM notes` as `appuser` | works |
| `DELETE FROM notes` | `permission denied for table notes` |
| `UPDATE notes ...` | `permission denied for table notes` |
| `DROP TABLE notes` | `must be owner of table notes` |
| `CREATE TABLE teste ...` | `permission denied for schema public` |

The last one comes from a change in PostgreSQL 15: ordinary roles can no longer create objects in the
`public` schema by default.

## Step 8: Continuous integration with GitHub Actions

Until now I tested every change by hand: bring the stack up, call the endpoints, check the logs. That
depends on remembering to do it, it runs on a machine that already has images, caches and an `.env`
file, and nobody visiting the repository can see that it was done. Continuous integration solves the
three problems: on every push, a clean machine builds the project and runs the tests the same way, and
the result is public.

I had no experience with CI, so the AI assistant first explained the concepts and how GitHub Actions
works. At my request, it then wrote the test script and the workflow and showed them to me for review. I
pushed the changes and followed the run in the Actions tab, which passed on the first attempt.

### What I did

1. Added `tests/smoke.sh`, a script that tests the running stack and exits with 1 if any test fails.
2. Added the workflow `.github/workflows/ci.yml`:

   ```yaml
   on:
     push:
       branches: [main]
     pull_request:
       branches: [main]

   permissions:
     contents: read

   jobs:
     smoke-test:
       runs-on: ubuntu-latest
       timeout-minutes: 15
       steps:
         - uses: actions/checkout@v7
         - run: cp .env.example .env
         - run: docker compose config --quiet
         - run: docker compose up -d --build --wait --wait-timeout 180
         - run: docker compose ps -a
         - run: ./tests/smoke.sh
         - if: failure()
           run: docker compose logs
         - if: always()
           run: docker compose down -v
   ```

3. Pushed, checked that the run was green, and added the status badge to both READMEs.

### What I learned

**The GitHub Actions vocabulary.**

| Concept | Meaning | Here |
|---------|---------|------|
| Workflow | a YAML file in `.github/workflows/`; any YAML file there is picked up | `ci.yml` |
| Event | what starts the workflow (`on:`) | a push or pull request to `main` |
| Runner | the machine it runs on, a fresh VM for every run, destroyed afterwards | `ubuntu-latest`, which already has Docker and Compose |
| Job | a group of steps that run on the same runner | `smoke-test` |
| Step | one command (`run:`) or one ready-made action (`uses:`) | checkout, `.env`, `up`, tests, `down` |
| Action | a reusable step written by others, like a library | `actions/checkout`, which copies the repository into the empty VM |

**The exit code decides again.** A step that ends with a non-zero code fails the job, the same rule as
the health checks. Without an `if:`, a step only runs when every step before it passed, so a failed `up`
skips the tests. `if: failure()` runs only after a failure, which is where the container logs are
printed, and `if: always()` runs in every case.

**CI has no `.env`.** The real one never leaves my machine, and with `${...:?}` in the Compose file the
stack refuses to start without it. Copying `.env.example` is enough on a throwaway runner, and it turns
CI into a check on the example file too: a variable added to Compose but forgotten in `.env.example`
breaks the build.

**`--wait` uses the health checks from step 7.** `docker compose up --wait` returns once the services are
healthy and fails if one becomes unhealthy, so the tests never start against a stack that is still
booting.

**Least privilege applies to CI as well.** By default the workflow gets a token with several permissions
on the repository. `permissions: contents: read` limits it to reading the code, which is all it needs.
`timeout-minutes: 15` stops a stuck run long before the default limit of 6 hours.

**Testing the hardening, not only the features.** The script has two groups of tests. The functional ones
check the landing page, `/health`, and adding and listing a note. The hardening ones check that the server
versions stay hidden, that Nginx cannot reach the database, that Tomcat does not run as root, and that
the application's database user cannot delete data. If a future change undoes part of step 7 by
accident, CI turns red.

**Negative tests need a positive partner.** A test that proves something is impossible can pass for the
wrong reason: "Nginx cannot reach the database" would also pass if the Nginx container were stopped. So
each negative test has a positive one beside it ("Nginx can reach Tomcat", "the app user can read notes"),
and the `DELETE` test checks that the error is `permission denied` rather than a login failure. Running the
script against a wrong port confirmed that it fails and exits with 1.

**The same script runs locally and in CI.** The workflow only says when and where; the tests live in the
script, so `./tests/smoke.sh` in my terminal shows exactly what CI will see.

**Every run starts from zero.** Since the runner is destroyed after each run, every build downloads the
images and the Maven dependencies again. GitHub Actions has a cache stored outside the VM that could keep
the Maven dependencies and Docker layers between runs. I left it out on purpose: it complicates the
workflow, a couple of minutes per run is acceptable here, and a build from scratch proves the project
works on a machine with nothing on it.

## Step 9: Monitoring with Prometheus and Grafana

Until now I knew the stack worked because I tested it by hand, and CI told me it worked at one moment in
time. Monitoring answers a different question: how the services behave over time, for example how many
requests Nginx is handling or how many connections the database has open. This step adds Prometheus to
collect the numbers and Grafana to show them, one piece at a time, testing each before the next.

I wrote the Compose services and the configuration files. The AI assistant explained the concepts, gave me
the structure of each file, looked up the current image versions, validated my files and found an
indentation error in one of them.

### The design

```
nginx (stub_status) <── nginx-exporter ──┐
                                         ├── prometheus <── grafana
db (pg_monitor role) <── postgres-exporter ┘
```

Prometheus lives on its own `monitoring` network and nowhere else. Each exporter will join the network of
the service it observes and the `monitoring` network, so Prometheus can read the exporter without ever
reaching the database or Nginx directly. This keeps the isolation from step 7: Prometheus sees the
exporters, not the services behind them.

All the images are pinned to the versions that were current when I built this, after looking them up on
Docker Hub rather than using `latest`: `prom/prometheus:v3.17.0` and `grafana/grafana:13.3.3`.

### Prometheus

#### What I did

1. Declared a `monitoring` network and a `prometheusdata` volume in `docker-compose.yml`.
2. Wrote `monitoring/prometheus.yml`:

   ```yaml
   global:
     scrape_interval: 15s

   scrape_configs:
     - job_name: prometheus
       static_configs:
         - targets: ["localhost:9090"]
   ```

3. Added a `prometheus` service that mounts that file read-only at `/etc/prometheus/prometheus.yml`, keeps
   its data in the `prometheusdata` volume at `/prometheus`, joins only `monitoring`, and publishes its
   port as `127.0.0.1:9090:9090`.
4. Started it and checked **Status, Target health** at `http://localhost:9090`, where the target showed
   `UP`, and queried the `up` metric, which returned `1`.

#### What I learned

**The vocabulary.** A metric is a named number that changes over time, such as `nginx_connections_active`.
A service can publish its metrics as plain text at a path like `/metrics`. A target is an address
Prometheus collects them from, and every 15 seconds it makes a `GET` request to each one (a scrape) and
stores the values with a timestamp in its own time-series database. This is the pull model: Prometheus
fetches the data, and the services do not need to know it exists. A job is a group of targets with the
same role. An exporter is a small program that translates a service that does not speak this format, such
as Nginx or PostgreSQL, into one that does.

**`localhost` means "this container".** Inside the Prometheus container, `localhost:9090` is Prometheus
itself, which is why it can monitor itself with that address and why it would not reach anything on my
machine. To reach another container the target uses the service name, the same way Nginx reaches
`app:8080`, and it works only if both containers share a network.

**A bind mount for the configuration, a volume for the data.** The configuration file lives in the
repository and is mounted read-only, like Nginx's `default.conf`. The collected data changes at runtime
and must outlive the container, so it goes in a named volume. By default Prometheus keeps 15 days of
data.

**Publishing on `127.0.0.1`.** `"127.0.0.1:9090:9090"` publishes the port only on the machine's loopback
interface, so I can open the interface from my browser but nobody on the network can. Without the
`127.0.0.1:` prefix, Docker publishes on every interface. Prometheus has no authentication by default,
which is one more reason not to expose it. The image also runs as the unprivileged `nobody` user (UID
65534).

**Validating a configuration before using it.** `promtool`, which ships in the Prometheus image, checks a
file without starting the server:

```
docker run --rm --entrypoint promtool -v "$PWD/monitoring/prometheus.yml:/p.yml:ro" \
  prom/prometheus:v3.17.0 check config /p.yml
```

**Prometheus reads its configuration at startup.** After editing `prometheus.yml`, the container needs a
`docker compose restart prometheus`. As the file is mounted on its own, some editors replace it with a new
file that the container does not see until it restarts.

#### Troubleshooting

**An indentation error in `prometheus.yml`.** I wrote `static_configs:` with three spaces instead of
four, so it was not aligned with `job_name`. `promtool` reported
`parsing YAML file: yaml: line 5: did not find expected '-' indicator`, and the container started and
stopped straight away. In a YAML list item, the keys that follow `- job_name` must line up with
`job_name`, not with the dash.

### Grafana

#### What I did

1. Added a variable to `.env` and `.env.example` for the Grafana administrator password
   (`GRAFANA_ADMIN_PASSWORD`, a random value in `.env` and a placeholder in `.env.example`). I first named
   it `GF_PASSWORD`, then renamed it, because Grafana treats variables starting with `GF_` as
   configuration, which made the name confusing.
2. Wrote `monitoring/grafana/datasources.yml`:

   ```yaml
   apiVersion: 1

   datasources:
     - name: Prometheus
       type: prometheus
       access: proxy
       url: http://prometheus:9090
       isDefault: true
   ```

3. Added a `grafana` service that mounts that file read-only in
   `/etc/grafana/provisioning/datasources/`, keeps its data in a `grafanadata` volume at
   `/var/lib/grafana`, joins only `monitoring`, publishes `127.0.0.1:3000:3000` and waits for Prometheus.
   Its environment sets the administrator password from `.env`, with the same `${...:?}` check as the
   other secrets, and disables self-registration with `GF_USERS_ALLOW_SIGN_UP`.
4. Opened `http://localhost:3000`, logged in as `admin`, found the Prometheus data source already there
   and pressed **Save & test**, which answered `Successfully queried the Prometheus API`.

#### What I learned

**Grafana stores no metrics.** It is only the interface: it connects to a data source, asks it questions
in a query language (PromQL) and draws the answers.

**Provisioning keeps the configuration in Git.** Grafana reads the files in `/etc/grafana/provisioning/`
when it starts and creates the data source from them, so nobody has to click through the interface, and
whoever clones the repository gets a working Grafana. It is the same idea as the `db/init` scripts.

**Who queries Prometheus.** With `access: proxy`, the Grafana container makes the queries, not my browser.
That is why the URL is `http://prometheus:9090`, with the service name, and not `localhost`, which inside
the Grafana container would be Grafana itself.

**The example file matters for CI.** CI builds the `.env` from `.env.example`, and a variable that
Compose requires with `:?` and the example file lacks would stop the stack from starting. Adding the
variable to both files at the same time avoids that.

**Checks.** An authenticated call with a wrong password returns `401`, the health endpoint
(`/api/health`) reports the database as `ok`, and the container runs as the unprivileged user `472`.

### Nginx metrics

The first real exporter. Nginx does not publish metrics in Prometheus format, but it has a small built-in
module, `stub_status`, that shows basic counters. An exporter reads that page and translates it.

```
web (stub_status on :8081) <── nginx-exporter (:9113) <── prometheus
```

I wrote the second `server` block, the exporter service and the new Prometheus job. The AI assistant
explained the design, then reviewed my files and found two mistakes that none of the validation commands
reports (see Troubleshooting).

#### What I did

1. Added a second `server` block to `nginx/conf.d/default.conf`:

   ```nginx
   server {
       listen 8081;

       location = /stub_status {
           stub_status;
       }
   }
   ```

2. Checked the separation with two requests: `curl localhost:8080/stub_status` returns a 404 from Tomcat,
   while the page answers from inside the container on port 8081.
3. Added an `nginx-exporter` service (`nginx/nginx-prometheus-exporter:1.5.4`) that reads that page, joins
   the `frontend` and `monitoring` networks, has no `ports:` and waits for `web`:

   ```yaml
   command: --nginx.scrape-uri=http://web:8081/stub_status
   ```

4. Added a job to `monitoring/prometheus.yml`, with the target `nginx-exporter:9113`.
5. Recreated the stack, restarted Prometheus and checked **Target health** and the metrics.

#### What I learned

**A separate `server` block keeps the page private.** Nginx picks the `server` by the port a request
arrives on. A `location /stub_status` inside the public server would have been reachable on port 8080 by
anyone, exposing the server's counters. In its own block on port 8081, which is not in the Compose
`ports:`, it is only reachable from inside the Docker network. The exporter is a client of Nginx: the
`web` service itself did not change image or configuration beyond that block.

**The exporter sits between two networks.** It joins `frontend` to read Nginx and `monitoring` to be read
by Prometheus. Prometheus is on `monitoring` only, so it cannot reach Nginx or the database itself: from
its container, `web` and `db` do not even resolve (`bad address`). The exporter has no `ports:`, so it is
not reachable from the host either, and it runs as the unprivileged user 1001.

**Where the exporter's port comes from.** The image declares no exposed ports. The default,
`--web.listen-address=:9113`, appears in the program's own `--help` and in its startup log
(`Listening on address=[::]:9113`). The reliable source is the help output or the log of the exact version
in use, not memory.

**What `stub_status` reports.** Active connections, the totals of accepted and handled connections and
requests, and how many connections are reading, writing or waiting. The exporter publishes them as
`nginx_connections_active`, `nginx_http_requests_total` and so on, plus `nginx_up`, which is 1 when the
exporter can read the page. After some requests, `nginx_http_requests_total` went up in step with them.

**Job names describe what is measured.** The job name is added to every metric and appears in queries and
dashboards, so it should say what it measures (`nginx`) rather than what kind of program it is
(`exporter`), especially since a second exporter comes next.

#### Troubleshooting

**`Connection refused` on `localhost:8081`.** The `wget` inside the container failed even though Nginx was
listening. `localhost` resolves to `::1` (IPv6) first, and `listen 8081;` only listens on IPv4. With
`127.0.0.1` it worked. It does not affect the exporter, which connects to `web:8081`, a name that resolves
to the container's IPv4 address. A service that listens only on IPv4 refuses connections made to `::1`.

**Two mistakes that validated fine.** The exporter's `--nginx.scrape-uri` had no path, so it would have
requested `/` on port 8081, which is a 404, and reported `nginx_up 0`. The Prometheus target had no port,
and without one Prometheus uses 80 rather than 9113. `docker compose config` and `promtool` check the
syntax, not whether the addresses make sense, so the only real check is the **Target health** page and a
query such as `nginx_up`.

### PostgreSQL metrics

The second exporter follows the same pattern as the Nginx one, with one new problem: it has to log in to
the database, so it needs credentials, and they must not end up in the repository.

```
db (role with pg_monitor) <── postgres-exporter (:9187) <── prometheus
      backend network            backend + monitoring        monitoring
```

I found the exporter's connection options in its `--help` and wrote the Compose service. The AI assistant
tested the approach on a throwaway database first, wrote the init script `db/init/03-exporter-user.sh`
(a small variation of the script from step 7) and pointed out that my service was missing its `command`
and its `secrets` list.

#### What I did

1. Added `EXPORTER_DB_USER` and `EXPORTER_DB_PASSWORD` to `.env` and `.env.example`, and passed them to
   the `db` service.
2. Created the role in `db/init/03-exporter-user.sh`:

   ```sql
   CREATE ROLE :"exporter_user" LOGIN PASSWORD :'exporter_password';
   GRANT pg_monitor TO :"exporter_user";
   ```

3. Declared two Compose secrets whose values come from those variables:

   ```yaml
   secrets:
     exporter_password:
       environment: EXPORTER_DB_PASSWORD
     exporter_user:
       environment: EXPORTER_DB_USER
   ```

4. Added the `postgres-exporter` service on the `backend` and `monitoring` networks, with no `ports:`, that
   waits for a healthy database and receives the secrets:

   ```yaml
   command:
     - --datasource.uri=db:5432/${POSTGRES_DB}?sslmode=disable
     - --datasource.user-file=/run/secrets/exporter_user
     - --datasource.pass-file=/run/secrets/exporter_password
   ```

5. Added a `postgres` job to `monitoring/prometheus.yml` with the target `postgres-exporter:9187`.
6. Recreated the database with `docker compose down -v`, so the new init script would run, and checked the
   targets and metrics.

#### What I learned

**`pg_monitor` shows how the database behaves, not what it holds.** It is a predefined role that can read
the statistics views (connections, transactions, sizes) and nothing else. On a throwaway database, the
exporter's role could read `pg_stat_database` but got `permission denied for table notes`. Together with
`postgres` and `appuser`, this is the third role, each with just what it needs.

**This exporter reads its credentials from files.** Its options are `--datasource.uri`,
`--datasource.user-file` and `--datasource.pass-file`. A password passed as an environment variable with
`-e` is visible in `docker inspect`, and one written in the Compose file would be in Git.

**Compose secrets turn a variable into a file.** A secret declared with `environment: NAME` takes its
value from a variable, which Compose reads from `.env`, and creates the file `/run/secrets/<name>` inside
the containers that list it. I checked on a test project that this works with values from `.env`, and the
file is readable by everyone (`-r--r--r--`), so the exporter, which runs as `nobody`, can read it. The
password lives only in `.env` and in that file, and not in the Compose file or in the container's
environment. Declaring a secret at the top level is not enough: each service must list the secrets it
receives, or the files do not exist in its container.

**`sslmode=disable` is needed here.** The PostgreSQL image has TLS turned off and the exporter asks for it
by default. Without it, the exporter log says `pq: SSL is not enabled on the server` and `pg_up` stays 0.
With `?sslmode=disable` the metrics appear. This is acceptable because the connection stays inside the
internal `backend` network.

**One database, three users.** Querying `pg_stat_activity` showed one connection each from `appuser`
(Tomcat's pool), the exporter's role and `postgres` (my own `psql`). The metric
`pg_stat_database_numbackends` reports 3, and the isolation from step 7 still holds: Prometheus cannot
resolve `db`, and port 9187 is not published.

**The exporter's port.** The image declares `9187/tcp` as an exposed port, so it appears in
`docker image inspect`, and the startup log confirms it (`Listening on address=[::]:9187`).

#### Troubleshooting

**An incomplete service.** My first version of the service had the image, the networks and the
`depends_on`, but no `command` and no `secrets:` list. `docker compose config` accepted it, because the
syntax is valid, but the exporter would not have known where the database was or how to log in. As with
the Nginx exporter, the check that matters is the target state in Prometheus and a query such as `pg_up`.

**A harmless warning.** At startup the exporter logs `Error loading config ... postgres_exporter.yml`. It
looks for an optional configuration file that does not exist, and runs with its defaults.

### A dashboard as a file

With the data flowing into Prometheus, Grafana had a data source but nothing to look at. A dashboard built
by clicking in the interface would live in Grafana's own volume and disappear with it, so I provisioned it
from the repository, the same way as the data source.

The AI assistant wrote the dashboard JSON, which is long and verbose and not what I set out to learn.
I added the mounts to the Compose file.

#### What I did

1. Used a dashboard file, `monitoring/grafana/dashboards/stack-overview.json`, with nine panels: a status
   row (Prometheus, Nginx and PostgreSQL as `UP` or `DOWN`, the database size and its connections), the
   Nginx requests per second and connections, and the PostgreSQL open connections and transactions per
   second.
2. Added a provider file, `monitoring/grafana/dashboards.yml`, that tells Grafana to read dashboards from
   `/etc/grafana/dashboards`.
3. Mounted both in the `grafana` service, read-only:

   ```yaml
   - ./monitoring/grafana/dashboards.yml:/etc/grafana/provisioning/dashboards/dashboards.yml:ro
   - ./monitoring/grafana/dashboards:/etc/grafana/dashboards:ro
   ```

4. Recreated Grafana and opened the dashboard at `http://localhost:3000`.

#### What I learned

**Two files, two jobs.** The provider file tells Grafana where to look, and it goes in the
`provisioning/dashboards/` folder, which Grafana reads at startup. The dashboards themselves are plain JSON
files in the folder it points to. Adding another dashboard later only means adding another `.json` file.

**A file goes to a file, and a folder goes to a folder.** My first version mounted the provider file at
the path of the dashboards folder, and used a name with no `./` in front, which Compose reads as a
volume and not as a folder in the repository. Compose accepted it, because the syntax is valid. Two mounts
to the same destination keep only the last one, so one of my lines disappeared without a warning. The
command that shows what Compose understood is `docker compose config`, not `--quiet`.

**The dashboard comes from the repository, not from the interface.** The provider has
`allowUiUpdates: false` and the dashboard is marked as not editable, so a change made by hand in the
interface does not survive a restart. The version in Git is the one that counts, and whoever clones the
repository gets the same dashboard. Grafana does not need to know the data source's identifier, because
the panels use the default data source, which is the one provisioned from `datasources.yml`.

**Testing a dashboard without a browser.** Before I mounted anything in my own Grafana, the assistant
started a throwaway Grafana container with the same files, checked that it found the dashboard and sent
every panel query through Grafana's API: all 13 returned data. The same check against my own stack shows
`finished to provision dashboards` in the Grafana log.

**Rates, not totals.** The Nginx and PostgreSQL counters only ever increase, so the graph of a total is a
rising line that says little. `rate(metric[1m])` turns it into a per-second value averaged over the last
minute, which is what the request and transaction panels use.

**What the status panels mean.** `nginx_up` and `pg_up` say whether the exporter can reach its service,
which is more useful than `up`, which only says whether Prometheus can reach the exporter.

### Testing the monitoring

The CI pipeline already starts the whole stack, including Prometheus and Grafana, so the monitoring should be
tested there too, in the same way as the hardening of step 7. The AI assistant wrote the new tests in
`tests/smoke.sh`, in a new "Monitoring" group of ten, and I checked that they pass on my stack.

| Test | What it protects |
|------|------------------|
| all Prometheus targets are up | the three jobs (Prometheus, Nginx, PostgreSQL) are being scraped |
| Nginx and PostgreSQL metrics are collected | `nginx_up` and `pg_up` are 1, and real series exist |
| Grafana has the dashboard | the provisioned dashboard was found by Grafana |
| Prometheus and Grafana are published on localhost only | the ports stay closed to the network |
| the exporters are not published | the exporters are reachable only through the Docker network |
| Prometheus cannot reach Nginx or the database directly | the network isolation survives the new services |
| the exporter's database user can read statistics but not `notes` | `pg_monitor` stays limited to statistics |

**Retrying instead of waiting.** `docker compose up --wait` only waits for services that have a health
check, and Prometheus and the exporters have none. Right after startup, Prometheus may have scraped the
PostgreSQL exporter before it was ready, and it would only try again 15 seconds later. The tests that depend
on collected data therefore retry every 3 seconds for up to a minute, and fail only if the condition never
becomes true. The checks that read a fixed fact, such as which ports are published, run once.

**Each negative test checks the reason.** "Prometheus cannot reach the database" passes only if the error is
`bad address`, a name that does not resolve, and not any failure at all. The exporter's `permission denied`
test is the same: it proves the role is restricted and not that the login failed.

**Port checks without parsing JSON.** `docker compose port <service> <port>` prints the published address, such
as `127.0.0.1:9090`, or `:0` when nothing is published, so a single `grep` on the address verifies both the
loopback binding and the absence of a published port.

**The password is not shown.** The Grafana test reads the administrator password from `.env` and hands it to
`curl` through its configuration on standard input, so it never appears in the process list or in the CI
log.

**Cost.** With four more images to download, the CI run took 1 minute and 12 seconds, well below the 15-minute
limit of the job.

## Step 10: Protecting the application at the edge

Nginx is the only way in, so it is the right place to stop the most common abuse before it reaches Tomcat.
This step adds a request rate limit, a request size limit and security headers to
`nginx/conf.d/default.conf`.

I decided early that this step would not change the firewall of the machine I am working on (see below).
The AI assistant wrote the configuration at my request and tested it on a throwaway Nginx with a fake
backend before I applied it, and I restarted the real one and tested it.

#### What I did

1. Added a rate limit: a shared zone at the top of the file, applied to the proxied `location`:

   ```nginx
   limit_req_zone $binary_remote_addr zone=per_ip:10m rate=10r/s;
   ...
   limit_req zone=per_ip burst=20 nodelay;
   limit_req_status 429;
   ```

2. Added a limit on the request body: `client_max_body_size 8k;`. The notes have at most 100 characters.
3. Added three security headers in the `server` block:

   ```nginx
   add_header X-Content-Type-Options "nosniff" always;
   add_header X-Frame-Options "DENY" always;
   add_header Referrer-Policy "no-referrer" always;
   ```

4. Restarted Nginx and checked the headers, then sent 60 requests in a row to see the limit work.
5. Added three tests to `tests/smoke.sh`, in an "Edge protection" group.

#### What I learned

**How the rate limit works.** `limit_req_zone` creates a table in memory with one counter per client
address (`$binary_remote_addr`), 10 MB in size, that allows 10 requests per second. It is a directive of the
`http` context, which is why it sits at the top of `default.conf`, outside the `server` block: Nginx includes
the file inside `http`. `limit_req` applies the zone to a `location`. The idea is a bucket that fills at
10 requests per second: `burst=20` lets a client use up to 20 extra requests at once, so a browser that opens
several things together is not punished, and `nodelay` serves them immediately and does not queue them.

**429, not 503.** By default Nginx rejects excess requests with 503, which looks like a server failure.
`limit_req_status 429` returns "Too Many Requests", which says what happened. The 60-request test gave 23
`200` responses and then almost only `429`, with an occasional `200` as the bucket refilled.

**What is limited.** The limit sits in the `location` that proxies to Tomcat. The static landing page is a
file and cheap to serve, and it is in a separate `location`, so 40 requests in a row all returned 200.

**Everything shares one address here.** Nginx sees the Docker network's gateway, `172.18.0.1`, as the client
(step 6), so on this machine all clients share a single counter. A real server needs to be checked for the
address Nginx actually sees, because the limit is per address.

**413 for large bodies.** `client_max_body_size` makes Nginx reject a larger body before it reaches the
application. A 20 KB request got `413 Request Entity Too Large`, and a small one went through.

**What the three headers do.** `nosniff` stops the browser from guessing a file's type, `X-Frame-Options:
DENY` prevents the page from being shown inside someone else's frame (clickjacking), and
`Referrer-Policy: no-referrer` stops the browser from telling other sites which page the visitor came from.
`always` adds them to error responses too: the `413` response carried them as well.

**`add_header` inheritance.** A `location` inherits the `add_header` lines of its `server` only if it has
none of its own. If one `location` added a header, it would lose these three. None of mine does, so all
responses, static and proxied, have them.

**Left out on purpose: Content-Security-Policy.** It is the strongest of these headers, but my landing page
has its CSS and JavaScript written inside the HTML, and a policy that allowed them would need
`'unsafe-inline'`, which removes most of its value. Using it properly would mean moving them to separate
files, and only `/` is served by Nginx from disk, so that would also change the routing.

**What cannot be seen in Grafana.** I had said the dashboard could show the 429 responses, and that was
wrong. `stub_status` only counts connections and requests in total, without the response code. Seeing them
would need the Nginx access log to be analysed, which is outside this project. They show in
`docker compose logs web` and in the output of `curl`.

**Tests that change what comes next.** The burst test empties the rate-limit bucket, so it runs last and
waits three seconds, enough for the bucket to refill, before it returns. Running the script twice in a row
passed both times.

#### The host firewall: a decision

I considered adding firewall rules to the machine I am working on, using the `DOCKER-USER` chain, and
decided against it. The reasons were that the rules would change the kernel of my own WSL2 distribution, that
a mistake could cut off Docker's networking, and that under WSL2 in `nat` mode it is Windows, and not the
Linux rules, that decides what the local network can reach. They belong on the machine where the project
will actually run, so what is in the repository is only guidance, in [DEPLOYMENT.md](DEPLOYMENT.md),
explicitly marked as not tested here.
