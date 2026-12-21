# Running this on a server

**English** | [Português](DEPLOYMENT.pt.md)

This page lists what to look at when moving the stack from a development machine to a real Linux server.
**None of it is applied or tested in this repository.** The stack was built and tested on a WSL2 machine
and in GitHub Actions, and the points below are guidance for the machine where it will actually run.

## Host firewall

Docker publishes a port by adding its own rules to the kernel's packet filter, and traffic to a published
port is forwarded straight to the container. A rule in the `INPUT` chain, which is where tools such as `ufw`
usually work, does not see it, so a port can look blocked and still be reachable.

- Rules that must apply to container traffic go in the `DOCKER-USER` chain, which Docker evaluates before
  its own rules and never overwrites.
- Start from a default of denying, and allow only what has to be reachable: the web port (and 443 once there
  is TLS) and SSH from trusted addresses.
- Check from another machine, not from the server itself. Connections from `localhost` take a different path
  and prove nothing about what the outside world can reach.
- Rules added by hand are lost on reboot unless they are saved by the distribution's persistence mechanism.

## TLS

The stack serves plain HTTP. On a real server, Nginx should listen on 443 with a certificate, redirect port
80 to it, and add an `Strict-Transport-Security` header once HTTPS works. Nginx already sends
`X-Forwarded-Proto`, but Tomcat does not use it yet (it has no `RemoteIpValve`), so the application would
need that valve to know the original scheme.

## Client addresses and the rate limit

The rate limit counts requests per client address. On the development machine Nginx sees the Docker
gateway (`172.18.0.1`) for every request, so everybody shares one counter (step 6 and step 10 of the notes).
On a Linux server, connections from other machines normally keep their real address, but check it in the
Nginx access log before relying on the limit.

## Secrets

- The values in `.env.example` are placeholders, and CI uses them. Never use them on a real server.
- Use long, different passwords for each account in `.env`, and make the file readable only by its owner
  (`chmod 600 .env`).

## Monitoring access

Prometheus and Grafana are published on `127.0.0.1` only. On a server, reach Grafana through an SSH tunnel
(`ssh -L 3000:localhost:3000 user@server`) instead of publishing it.

## Maintenance

- Image tags are pinned, so updates are deliberate: change the tag, rebuild and run the tests.
- `docker compose down -v` deletes the database. Back up the data first, for example with `pg_dump`.
