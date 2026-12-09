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
