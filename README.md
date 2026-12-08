# OCI Containerized Web Service (Scenario 1)

A minimal Flask web service running in a Docker container on an Oracle Cloud Infrastructure (OCI) Free Tier VM. The container restarts automatically after the app crashes and after the VM reboots, and only the application port and a source-restricted SSH port are reachable from the internet.

- **Endpoints:** `GET /` returns HTTP 200 and a short message; `GET /health` returns HTTP 200 and `{"status": "healthy"}` while the app is responsive.
- **Deployed image:** `oci-webapp:1.0.0` (image ID: `[TODO: sha256:... from docker inspect]`)

---

## Architecture

```
 Evaluator / browser
        │  HTTP :8080
        ▼
┌──────────────────────── OCI VCN ────────────────────────────┐
│  Internet Gateway ──► Public subnet                           │
│                       Security list (stateful ingress):       │
│                         • TCP 22   from <my IP>/32  (SSH)     │
│                         • TCP 8080 from 0.0.0.0/0   (app)     │
│                                                               │
│   ┌──────────── Ubuntu VM (VM.Standard.A2.Flex) ─────────────────┐  │
│   │  Host firewall (iptables, OCI default: deny except 22) │  │
│   │  systemd ──► docker.service (enabled at boot)          │  │
│   │                 │                                      │  │
│   │                 ▼  restart policy: unless-stopped      │  │
│   │   ┌───── Container "oci-webapp" ─────────────────┐     │  │
│   │   │ python:3.12-slim · user: appuser (non-root)  │     │  │
│   │   │ Flask built-in server on 0.0.0.0:8080        │     │  │
│   │   │ logs → stdout/stderr → docker logs           │     │  │
│   │   └──────────────────────────────────────────────┘     │  │
│   │        host :8080 ──(Docker port publish)──► :8080     │  │
│   └────────────────────────────────────────────────────────┘  │
└───────────────────────────────────────────────────────────────┘
```

A request passes three checkpoints: the **OCI security list** (cloud firewall, outside the VM), the **host firewall** (iptables), and the **app listening on `0.0.0.0:8080`** inside the container.

---

## Repository contents

| File | Purpose |
|---|---|
| `app.py` | Flask app with `/` and `/health`; binds `0.0.0.0`, port from `PORT` (default 8080), `debug=False` |
| `requirements.txt` | Pinned dependency: `Flask==[TODO: version]` |
| `Dockerfile` | Builds the image: slim base, non-root user, `STOPSIGNAL SIGINT` |
| `.gitignore` | Keeps keys, `.env`, `.venv/` and caches out of git |

---

## Prerequisites

- OCI Free Tier account with a VM: Canonical Ubuntu 22.04, shape VM.Standard.A2.Flex, public IPv4 in a public subnet with an internet gateway route
- SSH key pair for the VM (private key stored locally, not in this repo)
- Security list ingress rules: TCP 22 from my IP `/32`, TCP 8080 from `0.0.0.0/0`
- Docker Engine 27.5.1 installed from Docker's official apt repository (signed with Docker's GPG key)
- Git, with a repo-scoped GitHub deploy key on the VM

---

## Setup

### 1. Install Docker (official repo) and enable it at boot

```bash
sudo apt-get update
sudo apt-get install -y ca-certificates curl
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] \
https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}") stable" \
| sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo systemctl enable --now docker containerd
```

### 2. Host firewall

[TODO: paste the exact commands you ran, e.g.]

```bash
sudo iptables -L INPUT -n --line-numbers                      # find the REJECT rule
sudo iptables -I INPUT <line> -p tcp --dport 8080 -m state --state NEW -j ACCEPT
sudo netfilter-persistent save                                # saved BEFORE installing Docker
```

### 3. Get the code

```bash
git clone git@github.com:isaacgentry28/OCI-Final-Interview-Project.git
cd OCI-Final-Interview-Project
```

---

## Build, run, verify, stop

```bash
# Build
sudo docker build -t oci-webapp:1.0.0 .

# Run
sudo docker run -d \
  --name oci-webapp \
  --restart unless-stopped \
  -p 8080:8080 \
  oci-webapp:1.0.0

# Verify
sudo docker ps --filter name=oci-webapp
curl -i http://localhost:8080/
curl -i http://localhost:8080/health
curl -i http://<PUBLIC_IP>:8080/health                       # from my laptop
sudo docker inspect -f 'image={{.Config.Image}} id={{.Image}} policy={{.HostConfig.RestartPolicy.Name}}' oci-webapp
sudo docker exec oci-webapp whoami                           # appuser
sudo docker logs oci-webapp

# Stop (intentional: stays stopped, even across reboots)
sudo docker stop oci-webapp
sudo docker start oci-webapp                                 # bring it back
```

---

## Verification evidence

All timestamps UTC.

### Endpoints return HTTP 200

```
$ curl -i localhost:8080/health
HTTP/1.1 200 OK
Server: Werkzeug/3.1.9 Python/3.12.16
Date: Tue, 08 Dec 2026 20:28:01 GMT
Content-Type: application/json
Content-Length: 21
Connection: close

{"status":"healthy"}
```

[TODO: add `curl -i` output for `/`, and one request from your laptop to the public IP]

### Recovery after the app process is killed

The app process is killed with SIGKILL from the host. The container is **not** stopped intentionally:

```bash
sudo docker events --filter container=oci-webapp            # in a second terminal
sudo kill -9 $(sudo docker inspect -f '{{.State.Pid}}' oci-webapp)
sudo docker inspect -f 'restarts={{.RestartCount}}' oci-webapp
```

Two runs on 2026-12-08:

```
$ sudo docker inspect -f 'before: restarts={{.RestartCount}} started={{.State.StartedAt}}' oci-webapp
before: restarts=0 started=2026-12-07T21:57:50.173993359Z
$ sudo kill -9 $(sudo docker inspect -f '{{.State.Pid}}' oci-webapp)
$ sudo docker inspect -f 'after:  restarts={{.RestartCount}} started={{.State.StartedAt}}' oci-webapp
after:  restarts=1 started=2026-12-08T20:27:58.772088833Z
# second run
after:  restarts=2 started=2026-12-08T20:28:38.035037276Z
```

Docker events (`--filter event=die --filter event=start`):

```
2026-12-08T20:27:58.749326519Z container die   ... (execDuration=81008, exitCode=137, image=oci-webapp:1.0.0, name=oci-webapp)
2026-12-08T20:27:58.921856106Z container start ... (image=oci-webapp:1.0.0, name=oci-webapp)
2026-12-08T20:28:38.008496823Z container die   ... (execDuration=39, exitCode=137, image=oci-webapp:1.0.0, name=oci-webapp)
2026-12-08T20:28:38.196466890Z container start ... (image=oci-webapp:1.0.0, name=oci-webapp)
```

External health watcher (polling `/health` every 0.5 s from my laptop):

```
2026-12-08T20:27:58Z DOWN (http=000)
2026-12-08T20:27:59Z UP  (down ~1s)
2026-12-08T20:28:38Z DOWN (http=000)
2026-12-08T20:28:39Z UP  (down ~1s)
```

- `exitCode=137` = 128 + 9: the process was killed by SIGKILL (not an intentional `docker stop`).
- `RestartCount` went 0 → 1 → 2, and `StartedAt` changed each time.
- `execDuration=81008` on the first run (~22.5 h) shows the container had been running continuously since the previous day's reboot test.
- `/health` returned HTTP 200 after each restart.

### Startup after VM reboot

```bash
sudo reboot
# reconnect, then:
uptime -s
sudo docker inspect -f '{{.State.StartedAt}}' oci-webapp
curl -i http://localhost:8080/health
```

Reboot triggered from the OCI console on 2026-12-07. External health watcher (polling every 0.5 s, 2 s timeout):

```
2026-12-07T21:57:27Z 200      <- last success before reboot
2026-12-07T21:57:29Z DOWN     <- first failure
...
2026-12-07T21:57:52Z DOWN     <- last failure
2026-12-07T21:57:53Z 200      <- first success after reboot
```

On the VM afterward:

```
$ uptime
 20:24:22 up 22:26,  1 user,  load average: 0.00, 0.00, 0.00     # booted ~21:58Z on 12-07
$ sudo docker inspect -f '{{.State.StartedAt}}' oci-webapp
2026-12-07T21:57:50.173993359Z
```

The container started automatically after boot with no manual action, and the boot time, container start time and first healthy response all line up. [TODO: run `uptime -s` for an exact boot timestamp]

### Recovery times

| Event | Expected | Observed |
|---|---|---|
| App process killed (SIGKILL) | ~1–2 s: Docker restarts the container right away, then Flask starts | Docker `die` → `start` in **~173 ms and ~188 ms** (2 runs). Outage seen from outside: **≤ ~1 s** (limited by the watcher's 1 s clock) |
| VM reboot (from the OCI console) | ~1–2 min: VM boot + Docker start + container start | **~25 s** seen from outside (first failure 21:57:29Z, first success 21:57:53Z, ±2.5 s; DOWN checks are spaced by the 2 s timeout). Container `StartedAt` 21:57:50Z |
| Repeated crashes | Docker increases the delay between restarts (backoff) if the container keeps exiting soon after starting | Not tested |

---

## Network security

**Cloud network (OCI security list, stateful):**

| Direction | Protocol | Port | Source | Purpose |
|---|---|---|---|---|
| Ingress | TCP | 22 | `[my IP]/32` | SSH for me only |
| Ingress | TCP | 8080 | `0.0.0.0/0` | Application |
| Ingress | ICMP | (OCI defaults) | (OCI defaults) | Network error messages (e.g. "fragmentation needed") |

Stateful rules allow reply traffic automatically, so no matching egress rules are needed for responses.

**Host firewall (iptables):** the OCI Ubuntu image ships with rules that reject all inbound traffic except SSH. I added an INPUT rule for 8080 to test the app before it was containerized. When the app runs in Docker, traffic to the published port is redirected (DNAT) and passes through the **FORWARD** chain under rules Docker manages, not through INPUT. I saved my iptables rules **before** installing Docker so Docker's rules wouldn't be written into the saved rules file. [TODO: confirm with `sudo iptables -L FORWARD -n` and `sudo iptables -t nat -L DOCKER -n`]

---

## Key decisions

| Decision | Choice | Why |
|---|---|---|
| OS | Ubuntu 22.04 | Official Canonical image on OCI, easy Docker install via apt, and familiar, so I can troubleshoot quickly |
| Web framework | Flask | Two routes, very little code, well known |
| Server | Flask's built-in (Werkzeug) server, `debug=False` | Simplest setup; the app is PID 1, so a crash cleanly triggers Docker's restart policy. Not for production (see limitations). `debug=False` keeps Werkzeug's interactive debugger, which can run arbitrary code, turned off |
| Bind address | `0.0.0.0` | Inside a container, `127.0.0.1` is only reachable from the container itself, so the published port would not work |
| Base image | `python:3.12-slim` | Small, with fewer packages that could have vulnerabilities; the app only needs Python + Flask |
| Container user | Non-root `appuser` | Limits damage if the app is compromised. `COPY`'d code is root-owned, so the app can read but not modify itself |
| Stop signal | `STOPSIGNAL SIGINT` | As PID 1, the dev server ignores SIGTERM, so `docker stop` would wait 10 s and then SIGKILL. SIGINT uses Python's Ctrl+C handling for a clean, immediate stop |
| Dependencies | Pinned in `requirements.txt` | Repeatable builds |
| Docker install | Official Docker apt repo | Current stable release, matches Docker's docs, packages verified by signing key |
| Docker access | `sudo docker`, user not in the `docker` group | `docker` group membership is effectively root access |
| Image tag | `oci-webapp:1.0.0` (not `latest`) | The deployed version is always identifiable |
| Restart policy | `unless-stopped` | Restarts after crashes and reboots but respects an intentional stop. Tradeoff: a forgotten manual stop leaves the service down; in production, monitoring and alerting would catch this |
| GitHub access from the VM | Deploy key with write access to this repo only | Limited to one repo, so a compromised VM can't reach my other repos |

---

## Known limitations

- **No automated action on health checks.** Docker's restart policy only reacts when the process **exits**. If the app is alive but hung, `docker ps` still shows "Up" and nothing restarts it. `/health` would show the failure, but nothing checks it automatically, and plain Docker does not restart "unhealthy" containers even with a `HEALTHCHECK`. Fix: a watchdog that restarts the container after repeated `/health` failures, or an orchestrator with liveness probes.
- **No high availability.** One container on one VM is a single point of failure. If the VM fails, everything on it (Docker, the restart policy, the app) goes down together. Fix: two or more VMs in different fault domains behind an OCI Load Balancer that health-checks `/health`.
- **Development server.** Flask's built-in server is not built for production traffic. Production would use a WSGI server such as Gunicorn.
- **HTTP only.** No TLS. Production would terminate HTTPS at a load balancer or reverse proxy.
- **Redeploying causes a short outage.** Replacing the container means removing the old one before starting the new one.
- **Shallow health check.** `/health` only proves Flask can respond. The app has no dependencies; a real service would need to decide what "healthy" should include.
- **Log size isn't limited.** Docker's default json-file logs aren't rotated. Production would set `--log-opt max-size` / `max-file`.
- **SSH source IP.** SSH is limited to my current public IP, which changes between networks; the security list must be updated when it does.

---

## Cleanup

```bash
# Container and image
sudo docker rm -f oci-webapp
sudo docker rmi oci-webapp:1.0.0
sudo docker image prune -f
```

Cloud resources (OCI console):

1. Compute → Instances → terminate the instance (and delete its boot volume).
2. Networking → delete the VCN created for this project (removes its subnets, security list and gateways).
3. GitHub → repo Settings → Deploy keys → delete the VM's deploy key.

---

## Templates, tutorials and AI assistance

- Docker installation follows Docker's official Ubuntu install guide.
- Used Youtube to help with OCI resource set up
- I used Claude as a reviewer and explainer: it reviewed my code and Dockerfile, explained concepts (networking layers, signals, restart policies), and helped draft this README. All design decisions are my own, and I wrote and can explain and modify the implementation.
