#!/usr/bin/env bash
# LR7, part 2, tasks 6 and 8: roles of the Lambda functions and the policy of the application.
set -euo pipefail
source "$(dirname "$0")/common.sh"
TRUST='{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"lambda.amazonaws.com"},"Action":"sts:AssumeRole"}]}'
VPC_ACCESS=arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole
SQS_EXEC=arn:aws:iam::aws:policy/service-role/AWSLambdaSQSQueueExecutionRole

# mailer: reads the queue (the Lambda service does it with this role), writes logs, lives in the VPC.
aws iam create-role --role-name timecapsule-dev-mailer-role --assume-role-policy-document "$TRUST" \
  --tags $TAGS_KV --query Role.Arn --output text
aws iam attach-role-policy --role-name timecapsule-dev-mailer-role --policy-arn $SQS_EXEC
aws iam attach-role-policy --role-name timecapsule-dev-mailer-role --policy-arn $VPC_ACCESS

# opener: lives in the VPC; the Lambda service publishes the invocation record to the topic with this role.
aws iam create-role --role-name timecapsule-dev-opener-role --assume-role-policy-document "$TRUST" \
  --tags $TAGS_KV --query Role.Arn --output text
aws iam attach-role-policy --role-name timecapsule-dev-opener-role --policy-arn $VPC_ACCESS
aws iam put-role-policy --role-name timecapsule-dev-opener-role --policy-name timecapsule-dev-opener-publish \
  --policy-document "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Effect\":\"Allow\",\"Action\":\"sns:Publish\",\"Resource\":\"$TOPIC_ARN\"}]}"

# application: may publish events to this topic only (attached to timecapsule-dev-app-role).
POLICY_ARN=$(aws iam create-policy --policy-name timecapsule-dev-app-events \
  --description "TimeCapsule application publishes events to timecapsule-dev-events" --tags $TAGS_KV \
  --policy-document "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Effect\":\"Allow\",\"Action\":\"sns:Publish\",\"Resource\":\"$TOPIC_ARN\"}]}" \
  --query Policy.Arn --output text)
aws iam attach-role-policy --role-name timecapsule-dev-app-role --policy-arn "$POLICY_ARN"
echo "policy: $POLICY_ARN"
aws iam list-attached-role-policies --role-name timecapsule-dev-app-role --query 'AttachedPolicies[].PolicyName' --output text
