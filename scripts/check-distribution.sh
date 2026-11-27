#!/usr/bin/env bash
# Sends N requests and counts which instance/AZ answered each one,
# showing the ALB spreading traffic across Availability Zones.
# Usage: ./scripts/check-distribution.sh http://<alb-dns-name> [requests]
set -euo pipefail
URL="${1:?Usage: $0 <app-url> [requests]}"
N="${2:-30}"

for _ in $(seq "$N"); do
  curl -fsS "$URL/api/info" |
    python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["instance_id"], d["az"])'
done | sort | uniq -c
