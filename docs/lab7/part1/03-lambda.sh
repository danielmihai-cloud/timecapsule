#!/usr/bin/env bash
# LR7, part 1, task 2/3: Lambda function lab7-review-worker and its trigger.
#   ./03-lambda.sh create   creates the role, the function (code: lambda_function_v1.py) and the trigger
#   ./03-lambda.sh fix      uploads the fixed code (lambda_function.py)
set -euo pipefail
cd "$(dirname "$0")"
REGION=eu-central-1
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
ROLE=lab7-review-worker-role
Q_ARN=arn:aws:sqs:$REGION:$ACCOUNT:lab7-reviews-queue

case "${1:-}" in
create)
  aws iam create-role --role-name $ROLE --tags Key=Lab,Value=lab7 \
    --assume-role-policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"lambda.amazonaws.com"},"Action":"sts:AssumeRole"}]}' \
    --query Role.Arn --output text
  aws iam attach-role-policy --role-name $ROLE \
    --policy-arn arn:aws:iam::aws:policy/service-role/AWSLambdaSQSQueueExecutionRole
  rm -rf /tmp/pkg && mkdir /tmp/pkg && cp lambda_function_v1.py /tmp/pkg/lambda_function.py
  (cd /tmp/pkg && zip -q function.zip lambda_function.py)
  for i in 1 2 3 4 5 6; do   # the new role needs a few seconds before Lambda can use it
    if aws lambda create-function --function-name lab7-review-worker --runtime python3.12 \
        --role arn:aws:iam::$ACCOUNT:role/$ROLE --handler lambda_function.lambda_handler \
        --timeout 10 --memory-size 128 --zip-file fileb:///tmp/pkg/function.zip \
        --tags Lab=lab7 --query FunctionArn --output text; then break; fi
    sleep 5
  done
  # Batch of up to 10 messages, no waiting for a full batch (batching window 0).
  aws lambda create-event-source-mapping --function-name lab7-review-worker \
    --event-source-arn "$Q_ARN" --batch-size 10 --maximum-batching-window-in-seconds 0 \
    --query State --output text
  ;;
fix)
  rm -rf /tmp/pkg && mkdir /tmp/pkg && cp lambda_function.py /tmp/pkg/lambda_function.py
  (cd /tmp/pkg && zip -q function.zip lambda_function.py)
  aws lambda update-function-code --function-name lab7-review-worker \
    --zip-file fileb:///tmp/pkg/function.zip --query LastModified --output text
  ;;
*) echo "usage: $0 create|fix"; exit 1 ;;
esac
