# IronWeb — Hardened Two-Node Web & Application Server

A production-minded RHCSA lab built on **RHEL / Rocky / AlmaLinux 8 or 9** covering static networking, DNF/YUM repositories, SELinux custom ports, `firewalld`, `chrony`, `tuned`, `httpd`, and **rootless Podman containers**.

## PDF Topics Covered
- **Q1 (p.1):** Static IP, gateway, DNS, and hostname configuration (`nmcli` / `nmtui`)
- **Q2 (p.2 & p.9):** Custom `BaseOS` / `AppStream` repository configuration
- **Q3 (p.2):** SELinux troubleshooting for `httpd` on non-standard port `82` (`semanage port`)
- **Q8 (p.5):** NTP client configuration via `chrony`
- **Q14 (p.7):** Building and running a container (`watcher`) from a `Containerfile` as a non-root user (`andrew`)
- **Secondary Q3 (p.9):** System performance tuning with `tuned`

## Architecture
```text
┌──────────────────────────────┐        ┌──────────────────────────────┐
│ node1.domain0.example.com    │        │ node2.domain0.example.com    │
│ 172.24.0.110/24              │◄───────│ 172.24.0.111/24              │
│                              │ HTTP   │                              │
│ • httpd on TCP/82 (SELinux   │ :82    │ • Client verification        │
│   http_port_t + firewalld)   │        │ • Optional local DNF mirror  │
│ • Rootless Podman: watcher   │        │ • chrony + tuned             │
│   (user: andrew, port 8080)  │        │                              │
│ • chronyd + tuned            │        │                              │
└──────────────────────────────┘        └──────────────────────────────┘
```

## Directory Structure
- `configs/custom.repo` — DNF/YUM repo template (includes production `gpgcheck=1` guidance)
- `configs/httpd-port82.conf` — Apache config listening on port `82` serving `/var/www/html`
- `configs/chrony.conf.snippet` — NTP client directive for `chronyd`
- `container/Containerfile` — Rootless Podman image definition for `watcher`
- `container/app.sh` — Lightweight heartbeat/status responder executed inside `watcher`
- `scripts/setup-node1.sh` — Configures networking (optional), repo, `chrony`, `tuned`, SELinux, `firewalld`, `httpd`, and rootless `watcher` container
- `scripts/setup-node2-client.sh` — Verifies connectivity and HTTP access from `node2`
- `scripts/verify.sh` — Automated compliance check for all Project 01 objectives

## Quick Start (on a RHEL/Rocky/AlmaLinux VM)
```bash
# Preview every action without changing the system
./scripts/setup-node1.sh --dry-run

# Apply service, SELinux, firewall, tuned, and httpd setup
sudo ./scripts/setup-node1.sh --skip-network

# Build and run the rootless container as user `andrew`
su - andrew -c "podman build -t localhost/watcher:1.0 /path/to/01-hardened-web-app-server/container"
su - andrew -c "podman run -d --name watcher --replace localhost/watcher:1.0"

# Verify everything
sudo ./scripts/verify.sh
```

> **Note:** Pass `--configure-network` with `IFACE`, `IP_CIDR`, `GATEWAY`, `DNS`, and `HOSTNAME` environment variables if you also want `setup-node1.sh` to apply static networking via `nmcli`.

## Key Improvements Over the Exam PDF
- Configures **both** SELinux (`semanage port -a -t http_port_t -p tcp 82`) **and** `firewalld` (`--add-port=82/tcp --permanent`).
- Uses `nmcli` for scriptable, repeatable network configuration instead of only interactive `nmtui`.
- Documents `gpgcheck=1` with `gpgkey=` for real-world repos instead of blindly setting `gpgcheck=0`.
- Runs the `watcher` container **rootless** as `andrew`, matching RHEL 8/9 security standards.

## EC2 Verification Screenshot
![IronWeb EC2 dry-run output](docs/screenshots/ec2-setup-dry-run.jpg)

## Interview Talking Points
1. **Why does `httpd` fail on port 82 even when `httpd.conf` is valid and `firewalld` allows it?**  
   SELinux restricts `httpd_t` to ports labeled `http_port_t`. You confirm denials via `ausearch -m avc -ts recent` and fix them with `semanage port -a -t http_port_t -p tcp 82`.
2. **Why `semanage port` instead of `setenforce 0`?**  
   Disabling SELinux removes mandatory access control for the entire host; adding a targeted port label preserves least privilege across restarts and relabels.
3. **Why use Podman rootless containers on RHEL?**  
   No root daemon (`dockerd`); container processes run mapped to an unprivileged user namespace, limiting blast radius if compromised.
