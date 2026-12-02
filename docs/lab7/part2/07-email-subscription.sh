#!/usr/bin/env bash
# LR7, part 2, task 8: e-mail subscription to the topic, only for the records in which at least one capsule was opened.
# The record of the Lambda destination has no message attributes, so the filter applies to the message body.
#   ./07-email-subscription.sh you@example.com   (then confirm the subscription by the link in the e-mail)
set -euo pipefail
source "$(dirname "$0")/common.sh"
aws sns subscribe --topic-arn "$TOPIC_ARN" --protocol email --notification-endpoint "$1" \
  --attributes '{"FilterPolicyScope": "MessageBody", "FilterPolicy": "{\"responsePayload\": {\"count\": [{\"numeric\": [\">\", 0]}]}}"}' \
  --query SubscriptionArn --output text
