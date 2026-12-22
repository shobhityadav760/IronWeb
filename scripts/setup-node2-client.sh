#!/usr/bin/env bash
set -euo pipefail

# Project 01 - node2 client check against node1
TARGET_HOST="${1:-172.24.0.110}"
HTTP_PORT="${2:-82}"

echo "==> Checking ICMP reachability to ${TARGET_HOST}"
ping -c 3 "$TARGET_HOST"

echo "==> Checking HTTP response from http://${TARGET_HOST}:${HTTP_PORT}/"
curl -fsS -I "http://${TARGET_HOST}:${HTTP_PORT}/"
curl -fsS "http://${TARGET_HOST}:${HTTP_PORT}/"

echo "==> Checking local DNF repositories"
if command -v dnf >/dev/null 2>&1; then
    dnf repolist
fi

echo "==> Client verification complete."
