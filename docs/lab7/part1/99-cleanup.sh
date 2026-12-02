#!/usr/bin/env bash
# LR7, part 1: delete everything (trigger -> function and log group -> queues and topic -> role).
set -euo pipefail
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
for uuid in $(aws lambda list-event-source-mappings --function-name lab7-review-worker --query 'EventSourceMappings[].UUID' --output text); do
  aws lambda delete-event-source-mapping --uuid "$uuid" --query State --output text
done
sleep 15
aws lambda delete-function --function-name lab7-review-worker
aws logs delete-log-group --log-group-name /aws/lambda/lab7-review-worker || true
for q in lab7-reviews-queue lab7-reviews-dlq; do
  aws sqs delete-queue --queue-url "https://sqs.eu-central-1.amazonaws.com/$ACCOUNT/$q"
done
aws sns delete-topic --topic-arn "arn:aws:sns:eu-central-1:$ACCOUNT:lab7-reviews"
aws iam detach-role-policy --role-name lab7-review-worker-role \
  --policy-arn arn:aws:iam::aws:policy/service-role/AWSLambdaSQSQueueExecutionRole
aws iam delete-role --role-name lab7-review-worker-role
echo "lab7- resources left:"; aws resourcegroupstaggingapi get-resources --tag-filters Key=Lab,Values=lab7 --query 'ResourceTagMappingList[].ResourceARN' --output text
