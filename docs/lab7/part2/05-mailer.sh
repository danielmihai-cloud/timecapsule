#!/usr/bin/env bash
# LR7, part 2, tasks 6 and 9: Lambda function timecapsule-dev-mailer and its trigger (the queue timecapsule-dev-mail).
#   ./05-mailer.sh create    function in the private subnets + trigger
#   ./05-mailer.sh code      builds and uploads the code again
#   ./05-mailer.sh break     (task 9) wrong password of the database in the environment
#   ./05-mailer.sh fix       correct environment again
#   ./05-mailer.sh pause     disable the trigger (end of a session);  ./05-mailer.sh resume  enable it
set -euo pipefail
source "$(dirname "$0")/common.sh"
source "$(dirname "$0")/lib.sh"
FN=timecapsule-dev-mailer
LAMBDA_SG=$(sg_id timecapsule-dev-lambda-sg)
ESM=$(aws lambda list-event-source-mappings --function-name $FN --query 'EventSourceMappings[0].UUID' --output text 2>/dev/null || true)

case "${1:-}" in
create)
  build_zip timecapsule-mailer
  env_json MAIL_DELAY_SECONDS=3
  for i in 1 2 3 4 5 6; do
    if aws lambda create-function --function-name $FN --runtime python3.12 \
        --role arn:aws:iam::$ACCOUNT:role/timecapsule-dev-mailer-role --handler lambda_function.lambda_handler \
        --timeout 15 --memory-size 128 --zip-file "fileb://$ZIP" --environment file:///tmp/fn-env.json \
        --vpc-config "SubnetIds=$PRIVATE_SUBNETS,SecurityGroupIds=$LAMBDA_SG" --tags "$TAGS_MAP" \
        --query FunctionArn --output text; then break; fi
    sleep 8
  done
  rm -f /tmp/fn-env.json
  aws lambda wait function-active-v2 --function-name $FN
  # Batch of up to 3 messages (3 x 3 s of "mail delay" fits the timeout of 15 s), no waiting for a full batch,
  # at most 5 functions at the same time (5 connections to the database), failed messages return one by one.
  aws lambda create-event-source-mapping --function-name $FN --event-source-arn "$QUEUE_ARN" \
    --batch-size 3 --maximum-batching-window-in-seconds 0 --function-response-types ReportBatchItemFailures \
    --scaling-config MaximumConcurrency=5 --query '[UUID,State]' --output text
  ;;
code)
  build_zip timecapsule-mailer
  aws lambda update-function-code --function-name $FN --zip-file "fileb://$ZIP" --query LastModified --output text
  ;;
break)
  env_json MAIL_DELAY_SECONDS=3
  sed -i 's/"DB_PASSWORD": "[^"]*"/"DB_PASSWORD": "wrong-password"/' /tmp/fn-env.json
  aws lambda update-function-configuration --function-name $FN --environment file:///tmp/fn-env.json --query LastUpdateStatus --output text
  rm -f /tmp/fn-env.json
  ;;
fix)
  env_json MAIL_DELAY_SECONDS=3
  aws lambda update-function-configuration --function-name $FN --environment file:///tmp/fn-env.json --query LastUpdateStatus --output text
  rm -f /tmp/fn-env.json
  ;;
pause)  aws lambda update-event-source-mapping --uuid "$ESM" --no-enabled --query State --output text ;;
resume) aws lambda update-event-source-mapping --uuid "$ESM" --enabled --query State --output text ;;
*) echo "usage: $0 create|code|break|fix|pause|resume"; exit 1 ;;
esac
