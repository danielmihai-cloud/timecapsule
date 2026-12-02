#!/usr/bin/env bash
# LR7, part 1, tasks 1.1-1.3: topic, queues, redrive policy, subscription of the queue to the topic.
# Raw message delivery is switched off here on purpose (the report compares both modes).
set -euo pipefail
REGION=eu-central-1
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
TOPIC_ARN=arn:aws:sns:$REGION:$ACCOUNT:lab7-reviews
DLQ_ARN=arn:aws:sqs:$REGION:$ACCOUNT:lab7-reviews-dlq
Q_ARN=arn:aws:sqs:$REGION:$ACCOUNT:lab7-reviews-queue

aws sns create-topic --name lab7-reviews --tags Key=Lab,Value=lab7 --query TopicArn --output text

# DLQ keeps messages 14 days (the maximum): enough time to fix the function and redrive.
aws sqs create-queue --queue-name lab7-reviews-dlq \
  --attributes MessageRetentionPeriod=1209600 --tags Lab=lab7 --query QueueUrl --output text

python3 - "$DLQ_ARN" "$Q_ARN" "$TOPIC_ARN" > /tmp/q-attrs.json <<'PY'
import json, sys
dlq, queue, topic = sys.argv[1:4]
print(json.dumps({
    "VisibilityTimeout": "60",            # 6 x the Lambda timeout (10 s)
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
aws sqs create-queue --queue-name lab7-reviews-queue --attributes file:///tmp/q-attrs.json \
  --tags Lab=lab7 --query QueueUrl --output text

aws sns subscribe --topic-arn "$TOPIC_ARN" --protocol sqs --notification-endpoint "$Q_ARN" \
  --attributes RawMessageDelivery=false --query SubscriptionArn --output text
