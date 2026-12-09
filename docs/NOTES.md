# Learning Log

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
