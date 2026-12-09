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
