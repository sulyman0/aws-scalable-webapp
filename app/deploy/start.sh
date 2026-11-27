#!/bin/bash
# Started by systemd (see webapp.service). Non-secret settings come from
# /etc/webapp/webapp.env. Database credentials are read from Secrets Manager
# at start-up, so they live only in process memory and never on disk.
set -euo pipefail

PY=/opt/webapp/venv/bin/python

if [[ -n "${DB_SECRET_ARN:-}" ]]; then
  secret_json=$(aws secretsmanager get-secret-value \
    --secret-id "$DB_SECRET_ARN" --query SecretString --output text)
  DB_USER=$($PY -c 'import json,sys; print(json.load(sys.stdin)["username"])' <<<"$secret_json")
  DB_PASSWORD=$($PY -c 'import json,sys; print(json.load(sys.stdin)["password"])' <<<"$secret_json")
  export DB_USER DB_PASSWORD
fi

cd /opt/webapp/current
exec /opt/webapp/venv/bin/gunicorn \
  --bind 0.0.0.0:8080 \
  --workers 2 \
  --timeout 30 \
  --access-logfile - \
  app:app
