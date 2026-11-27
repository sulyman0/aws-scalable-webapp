#!/usr/bin/env bash
# Ships a new version of the app with zero downtime:
#   1. zips app/ and uploads it to the artifact bucket
#   2. points the SSM release parameter at the new zip
#   3. syncs static assets to S3 and invalidates CloudFront
#   4. starts an ASG instance refresh (instances replaced one by one, >= 50% healthy)
#   5. waits for the refresh and checks the new release is live
#
# Usage (from the repo root, after terraform apply):
#   ./scripts/deploy-release.sh [release-name]
# release-name defaults to a timestamp, e.g. app-20250101-120000
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TF="$ROOT/terraform/main"
out() { terraform -chdir="$TF" output -raw "$1"; }

ARTIFACT_BUCKET=$(out artifact_bucket)
ARTIFACT_PARAM=$(out artifact_param_name)
STATIC_BUCKET=$(out static_bucket)
DISTRIBUTION_ID=$(out cloudfront_distribution_id)
ASG=$(out asg_name)
APP_URL=$(out app_url)

RELEASE="${1:-app-$(date -u +%Y%m%d-%H%M%S)}"
RELEASE_KEY="releases/${RELEASE}.zip"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

echo "==> Packaging $RELEASE"
(cd "$ROOT/app" && zip -qr "$WORK/release.zip" . -x "tests/*" "*__pycache__*" "*.pyc" ".pytest_cache/*" "*.DS_Store")

echo "==> Uploading s3://$ARTIFACT_BUCKET/$RELEASE_KEY"
aws s3 cp "$WORK/release.zip" "s3://$ARTIFACT_BUCKET/$RELEASE_KEY"
aws ssm put-parameter --name "$ARTIFACT_PARAM" --value "$RELEASE_KEY" --type String --overwrite >/dev/null

echo "==> Publishing static assets and invalidating CloudFront"
aws s3 sync "$ROOT/app/static" "s3://$STATIC_BUCKET/static" --delete --cache-control "public, max-age=86400"
aws cloudfront create-invalidation --distribution-id "$DISTRIBUTION_ID" --paths "/static/*" >/dev/null

echo "==> Starting rolling instance refresh on $ASG"
ID=$(aws autoscaling start-instance-refresh \
  --auto-scaling-group-name "$ASG" \
  --preferences '{"MinHealthyPercentage":50,"InstanceWarmup":120}' \
  --query InstanceRefreshId --output text)

for _ in $(seq 1 60); do
  STATUS=$(aws autoscaling describe-instance-refreshes \
    --auto-scaling-group-name "$ASG" --instance-refresh-ids "$ID" \
    --query 'InstanceRefreshes[0].[Status,PercentageComplete]' --output text)
  echo "$(date +%T) $STATUS"
  case "$STATUS" in
    Successful*) break ;;
    Failed* | Cancelled* | Rollback*) echo "Instance refresh did not succeed"; exit 1 ;;
  esac
  sleep 30
done

echo "==> Smoke test"
for _ in 1 2 3 4 5; do
  if curl -fsS "$APP_URL/api/info" | grep -q "$RELEASE"; then
    echo "Release $RELEASE is live at $APP_URL"
    exit 0
  fi
  sleep 10
done
echo "Could not confirm $RELEASE at $APP_URL/api/info"; exit 1
