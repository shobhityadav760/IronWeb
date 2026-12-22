#!/usr/bin/env bash
set -euo pipefail

# Project 01 - node1 setup script (RHEL / Rocky / AlmaLinux 8/9)
# Defaults to dry-run? No, explicit --dry-run flag previews every command.

DRY_RUN=false
CONFIGURE_NETWORK=false
CONFIGURE_REPO=false
SKIP_FIREWALLD=false

IFACE="${IFACE:-eth0}"
CONN_NAME="${CONN_NAME:-Wired connection 1}"
IP_CIDR="${IP_CIDR:-172.24.0.110/24}"
GATEWAY="${GATEWAY:-172.24.0.254}"
DNS_SERVER="${DNS_SERVER:-172.24.0.254}"
TARGET_HOSTNAME="${TARGET_HOSTNAME:-node1.domain0.example.com}"
HTTP_PORT="${HTTP_PORT:-82}"
NTP_SERVER="${NTP_SERVER:-utility.domain0.example.com}"
CONTAINER_USER="${CONTAINER_USER:-andrew}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

usage() {
    cat <<EOF
Usage: sudo $0 [OPTIONS]

Options:
  --dry-run             Print commands without executing them
  --configure-network   Configure static IP and hostname using nmcli
  --configure-repo      Install configs/custom.repo to /etc/yum.repos.d/
  --skip-network        Explicitly skip network reconfiguration (default)
  --skip-firewalld      Do not install/enable firewalld (use AWS Security Group instead)
  -h, --help            Show this help message

Environment overrides:
  CONN_NAME, IP_CIDR, GATEWAY, DNS_SERVER, TARGET_HOSTNAME,
  HTTP_PORT, NTP_SERVER, CONTAINER_USER
EOF
}

run_cmd() {
    if $DRY_RUN; then
        printf '[DRY-RUN] %s\n' "$*"
    else
        "$@"
    fi
}

require_root() {
    if ! $DRY_RUN && [[ $EUID -ne 0 ]]; then
        echo "Error: run as root (or pass --dry-run)." >&2
        exit 1
    fi
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run) DRY_RUN=true ;;
        --configure-network) CONFIGURE_NETWORK=true ;;
        --skip-network) CONFIGURE_NETWORK=false ;;
        --skip-firewalld) SKIP_FIREWALLD=true ;;
        --configure-repo) CONFIGURE_REPO=true ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown option: $1" >&2; usage; exit 1 ;;
    esac
    shift
done

require_root

echo "==> Step 1: Networking & Hostname"
if $CONFIGURE_NETWORK; then
    run_cmd hostnamectl set-hostname "$TARGET_HOSTNAME"
    run_cmd nmcli connection modify "$CONN_NAME" \
        ipv4.method manual \
        ipv4.addresses "$IP_CIDR" \
        ipv4.gateway "$GATEWAY" \
        ipv4.dns "$DNS_SERVER" \
        connection.autoconnect yes
    run_cmd nmcli connection up "$CONN_NAME"
else
    echo "Skipping network reconfiguration (use --configure-network to enable)."
fi

echo "==> Step 2: Optional custom DNF/YUM repo"
if $CONFIGURE_REPO; then
    run_cmd install -m 0644 "$PROJECT_DIR/configs/custom.repo" /etc/yum.repos.d/custom.repo
    run_cmd dnf repolist
else
    echo "Skipping repo installation (use --configure-repo to enable)."
fi

echo "==> Step 3: Install required packages (httpd, policycoreutils-python-utils, chrony, tuned, podman)"
PKGS=(httpd policycoreutils-python-utils chrony tuned podman)
if ! $SKIP_FIREWALLD; then
    PKGS+=(firewalld)
fi
run_cmd dnf install -y "${PKGS[@]}"

echo "==> Step 4: Configure NTP client (chrony)"
if $DRY_RUN; then
    echo "[DRY-RUN] Add 'server $NTP_SERVER iburst' to /etc/chrony.d/rhcsa-lab.conf"
else
    install -d -m 0755 /etc/chrony.d
    echo "server ${NTP_SERVER} iburst" > /etc/chrony.d/rhcsa-lab.conf
fi
run_cmd systemctl enable --now chronyd

echo "==> Step 5: Configure recommended tuned profile"
run_cmd systemctl enable --now tuned
if $DRY_RUN; then
    echo "[DRY-RUN] tuned-adm profile \"\$(tuned-adm recommended)\""
else
    REC_PROFILE="$(tuned-adm recommended)"
    tuned-adm profile "$REC_PROFILE"
fi

echo "==> Step 6: Configure httpd on port ${HTTP_PORT} with SELinux + firewalld"
run_cmd install -m 0644 "$PROJECT_DIR/configs/httpd-port82.conf" /etc/httpd/conf.d/custom-port82.conf
if $DRY_RUN; then
    echo "[DRY-RUN] Write sample /var/www/html/index.html"
else
    cat > /var/www/html/index.html <<HTML
<!doctype html>
<html lang="en">
  <head><meta charset="utf-8"><title>RHCSA Hardened Web</title></head>
  <body><h1>node1 serving on port ${HTTP_PORT} with SELinux Enforcing</h1></body>
</html>
HTML
    restorecon -Rv /var/www/html
fi

if $DRY_RUN; then
    echo "[DRY-RUN] semanage port -a -t http_port_t -p tcp ${HTTP_PORT} (or -m if already mapped)"
else
    if semanage port -l | awk '$1 == "http_port_t" && $2 == "tcp"' | grep -qw "$HTTP_PORT"; then
        echo "Port ${HTTP_PORT}/tcp already labeled http_port_t."
    else
        semanage port -a -t http_port_t -p tcp "$HTTP_PORT"
    fi
fi

if $SKIP_FIREWALLD; then
    echo "Skipping firewalld configuration (--skip-firewalld). Ensure TCP/${HTTP_PORT} is allowed in your AWS Security Group."
else
    run_cmd systemctl enable --now firewalld
    run_cmd firewall-cmd --permanent --add-port="${HTTP_PORT}/tcp"
    run_cmd firewall-cmd --reload
fi
run_cmd httpd -t
run_cmd systemctl enable --now httpd

echo "==> Step 7: Prepare rootless Podman user (${CONTAINER_USER})"
if $DRY_RUN; then
    echo "[DRY-RUN] Ensure user ${CONTAINER_USER} exists and enable linger for user systemd services"
else
    if ! id "$CONTAINER_USER" >/dev/null 2>&1; then
        useradd -m "$CONTAINER_USER"
        echo "Created user ${CONTAINER_USER}. Set password manually with: passwd ${CONTAINER_USER}"
    fi
    loginctl enable-linger "$CONTAINER_USER"
fi

echo "Done. Build and run the rootless 'watcher' container as ${CONTAINER_USER}:"
echo "  su - ${CONTAINER_USER} -c \"podman build -t localhost/watcher:1.0 ${PROJECT_DIR}/container\""
echo "  su - ${CONTAINER_USER} -c \"podman run -d --name watcher --replace localhost/watcher:1.0\""
