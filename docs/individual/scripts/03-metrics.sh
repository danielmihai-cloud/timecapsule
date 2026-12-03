#!/usr/bin/env bash
# Individual work, B3/B4: what SES counted (CloudWatch namespace AWS/SES) and an alarm that tells about failed sending.
#   ./03-metrics.sh counts [hours]   Send, Delivery, Bounce, Complaint, Reject for the last hours (default 24)
#   ALERT_EMAIL=<address> ./03-metrics.sh alarm   the app log line "SesV2Exception" -> metric TimeCapsule/SesSendErrors ->
#                          alarm timecapsule-dev-ses-send-errors -> SNS topic timecapsule-dev-alerts -> email (confirm the subscription)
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
alarm)
  # SES metrics do not show a call that IAM refused, so the alarm watches the application log instead.
  TOPIC=$(aws sns create-topic --name timecapsule-dev-alerts --tags "Key=Project,Value=timecapsule" "Key=Environment,Value=dev" "Key=Owner,Value=danielmihai" "Key=Lab,Value=individual" --query TopicArn --output text)
  aws sns subscribe --topic-arn "$TOPIC" --protocol email --notification-endpoint "${ALERT_EMAIL:?set ALERT_EMAIL=<address for alerts>}" --query SubscriptionArn --output text
  aws logs put-metric-filter --log-group-name /ecs/$SERVICE --filter-name timecapsule-ses-errors --filter-pattern '"SesV2Exception"' \
    --metric-transformations metricName=SesSendErrors,metricNamespace=TimeCapsule,metricValue=1,defaultValue=0
  aws cloudwatch put-metric-alarm --alarm-name timecapsule-dev-ses-send-errors --alarm-description "TimeCapsule: the application could not send email through SES" \
    --namespace TimeCapsule --metric-name SesSendErrors --statistic Sum --period 60 --evaluation-periods 1 --threshold 1 \
    --comparison-operator GreaterThanOrEqualToThreshold --treat-missing-data notBreaching --alarm-actions "$TOPIC" \
    --tags Key=Project,Value=timecapsule Key=Environment,Value=dev Key=Owner,Value=danielmihai Key=Lab,Value=individual
  echo "alarm created; open the confirmation email from AWS Notifications and confirm the subscription"
  ;;
*) echo "usage: $0 counts [hours] | alarm"; exit 1 ;;
esac
