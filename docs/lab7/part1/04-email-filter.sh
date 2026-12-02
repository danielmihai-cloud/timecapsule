#!/usr/bin/env bash
# LR7, part 1, task 4: e-mail subscription that receives only reviews with rating 1 or 2.
# usage: ./04-email-filter.sh you@example.com   (then confirm the subscription by the link in the e-mail)
set -euo pipefail
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
TOPIC_ARN=arn:aws:sns:eu-central-1:$ACCOUNT:lab7-reviews
aws sns subscribe --topic-arn "$TOPIC_ARN" --protocol email --notification-endpoint "$1" \
  --attributes '{"FilterPolicy": "{\"rating\": [{\"numeric\": [\"<\", 3]}]}"}' \
  --query SubscriptionArn --output text
