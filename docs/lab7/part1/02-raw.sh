#!/usr/bin/env bash
# LR7, part 1, task 1.3: switch "Raw message delivery" of the queue subscription (on|off).
set -euo pipefail
MODE=${1:-on}
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
TOPIC_ARN=arn:aws:sns:eu-central-1:$ACCOUNT:lab7-reviews
SUB=$(aws sns list-subscriptions-by-topic --topic-arn "$TOPIC_ARN" \
  --query "Subscriptions[?Protocol=='sqs'].SubscriptionArn | [0]" --output text)
[ "$MODE" = on ] && VALUE=true || VALUE=false
aws sns set-subscription-attributes --subscription-arn "$SUB" \
  --attribute-name RawMessageDelivery --attribute-value "$VALUE"
aws sns get-subscription-attributes --subscription-arn "$SUB" \
  --query 'Attributes.RawMessageDelivery' --output text
