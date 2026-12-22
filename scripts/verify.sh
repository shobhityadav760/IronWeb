#!/usr/bin/env bash
set -euo pipefail

# Project 01 - node1 verification script
HTTP_PORT="${HTTP_PORT:-82}"
CONTAINER_USER="${CONTAINER_USER:-andrew}"
PASS=0
FAIL=0

check() {
    local label="$1"
    shift
    if "$@" >/dev/null 2>&1; then
        printf '[PASS] %s\n' "$label"
        PASS=$((PASS + 1))
    else
        printf '[FAIL] %s\n' "$label"
        FAIL=$((FAIL + 1))
    fi
}

check "Hostname configured" test -n "$(hostname -f 2>/dev/null || hostname)"
check "SELinux is Enforcing" bash -c '[[ "$(getenforce)" == "Enforcing" ]]'
check "SELinux maps TCP/${HTTP_PORT} to http_port_t" bash -c "semanage port -l | awk '\$1==\"http_port_t\" && \$2==\"tcp\"' | grep -qw '${HTTP_PORT}'"
if [[ "${SKIP_FIREWALLD:-false}" == "true" ]]; then
    printf '[SKIP] firewalld check (SKIP_FIREWALLD=true)\n'
else
    check "firewalld allows TCP/${HTTP_PORT}" bash -c "firewall-cmd --list-ports | grep -qw '${HTTP_PORT}/tcp'"
fi
check "httpd is active" systemctl is-active --quiet httpd
check "httpd is enabled" systemctl is-enabled --quiet httpd
check "HTTP responds on localhost:${HTTP_PORT}" curl -fsS "http://127.0.0.1:${HTTP_PORT}/"
check "chronyd is active" systemctl is-active --quiet chronyd
check "tuned is active" systemctl is-active --quiet tuned
check "Rootless watcher container user exists" id "$CONTAINER_USER"

echo "---"
printf 'Summary: %d passed, %d failed\n' "$PASS" "$FAIL"
[[ $FAIL -eq 0 ]]
