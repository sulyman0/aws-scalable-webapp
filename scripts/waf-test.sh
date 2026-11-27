#!/usr/bin/env bash
# Shows WAF in action: a normal request is allowed, a SQL injection attempt
# and an XSS attempt are blocked with 403 by the AWS managed rule groups.
# Usage: ./scripts/waf-test.sh http://<alb-dns-name>
set -euo pipefail
URL="${1:?Usage: $0 <app-url>}"

code() { curl -s -o /dev/null -w "%{http_code}" "$1"; }

echo "Normal request:        $(code "$URL/")"
echo "SQL injection attempt: $(code "$URL/?id=1%27%20OR%20%271%27%3D%271")"
echo "XSS attempt:           $(code "$URL/?q=%3Cscript%3Ealert(1)%3C%2Fscript%3E")"
