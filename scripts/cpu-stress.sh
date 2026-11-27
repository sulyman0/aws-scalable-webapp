#!/usr/bin/env bash
# Burns CPU on every instance in the Auto Scaling group through SSM Run Command
# (no SSH needed), which pushes average CPU over the target and triggers a scale-out.
# Usage: ./scripts/cpu-stress.sh <asg-name> [minutes]
set -euo pipefail
ASG="${1:?Usage: $0 <asg-name> [minutes]}"
MINUTES="${2:-10}"

PARAMS=$(cat <<JSON
{"commands":["for i in \$(seq \$(nproc)); do nohup timeout ${MINUTES}m sh -c 'while :; do :; done' >/dev/null 2>&1 & done", "echo started CPU load for ${MINUTES} minutes"]}
JSON
)

aws ssm send-command \
  --document-name AWS-RunShellScript \
  --targets "Key=tag:aws:autoscaling:groupName,Values=$ASG" \
  --parameters "$PARAMS" \
  --comment "CPU stress for auto scaling demo" \
  --query Command.CommandId --output text

echo "Watch: EC2 > Auto Scaling groups > $ASG > Activity, and the CloudWatch dashboard."
