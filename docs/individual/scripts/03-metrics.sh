#!/usr/bin/env bash
# Individual work, B3/B4: what SES counted (CloudWatch namespace AWS/SES) and an alarm that tells about failed sending.
#   ./03-metrics.sh counts [hours]   Send, Delivery, Bounce, Complaint, Reject for the last hours (default 24)
set -euo pipefail
source "$(dirname "$0")/common.sh"
H=${2:-24}
START=$(date -u -d "-$H hours" +%Y-%m-%dT%H:%M:%SZ); END=$(date -u +%Y-%m-%dT%H:%M:%SZ)
case "${1:-counts}" in
counts)
  for m in Send Delivery Bounce Complaint Reject; do
    printf '%-10s ' $m
    aws cloudwatch get-metric-statistics --namespace AWS/SES --metric-name $m --start-time "$START" --end-time "$END" \
      --period $((H * 3600)) --statistics Sum --query 'Datapoints[0].Sum' --output text
  done
  aws sesv2 get-account --query 'SendQuota.SentLast24Hours' --output text
  ;;
*) echo "usage: $0 counts [hours]"; exit 1 ;;
esac
