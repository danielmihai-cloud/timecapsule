#!/usr/bin/env bash
# LR7, part 2, task 5: topic timecapsule-dev-events, queue timecapsule-dev-mail with its DLQ,
# subscription of the queue to the topic.
set -euo pipefail
source "$(dirname "$0")/common.sh"

aws sns create-topic --name timecapsule-dev-events --tags $TAGS_KV --query TopicArn --output text

# DLQ keeps messages 14 days (the maximum): enough time to fix the function and redrive.
aws sqs create-queue --queue-name timecapsule-dev-mail-dlq \
  --attributes MessageRetentionPeriod=1209600 --tags "$TAGS_MAP" --query QueueUrl --output text

python3 - "$DLQ_ARN" "$QUEUE_ARN" "$TOPIC_ARN" > /tmp/q-attrs.json <<'PY'
import json, sys
dlq, queue, topic = sys.argv[1:4]
print(json.dumps({
    "VisibilityTimeout": "90",            # 6 x the timeout of the mailer (15 s)
    "MessageRetentionPeriod": "345600",   # 4 days (the default)
    "RedrivePolicy": json.dumps({"deadLetterTargetArn": dlq, "maxReceiveCount": 3}),
    "Policy": json.dumps({
        "Version": "2012-10-17",
        "Statement": [{
            "Effect": "Allow",
            "Principal": {"Service": "sns.amazonaws.com"},
            "Action": "sqs:SendMessage",
            "Resource": queue,
            "Condition": {"ArnEquals": {"aws:SourceArn": topic}},
        }],
    }),
}))
PY
aws sqs create-queue --queue-name timecapsule-dev-mail --attributes file:///tmp/q-attrs.json \
  --tags "$TAGS_MAP" --query QueueUrl --output text

# Raw message delivery: the queue gets the event itself, without the SNS envelope.
aws sns subscribe --topic-arn "$TOPIC_ARN" --protocol sqs --notification-endpoint "$QUEUE_ARN" \
  --attributes RawMessageDelivery=true --query SubscriptionArn --output text
