#!/usr/bin/env bash
# LR7, part 2, task 8: Lambda function timecapsule-dev-opener, its destination and the schedule
# timecapsule-dev-open-capsules (EventBridge Scheduler, once a minute).
#   ./06-opener.sh create | code | pause | resume
set -euo pipefail
source "$(dirname "$0")/common.sh"
source "$(dirname "$0")/lib.sh"
FN=timecapsule-dev-opener
OPENER_ARN=arn:aws:lambda:$AWS_DEFAULT_REGION:$ACCOUNT:function:$FN
SCHEDULER_ROLE=arn:aws:iam::$ACCOUNT:role/timecapsule-dev-scheduler-role
LAMBDA_SG=$(sg_id timecapsule-dev-lambda-sg)

case "${1:-}" in
create)
  build_zip timecapsule-opener
  env_json
  for i in 1 2 3 4 5 6; do
    if aws lambda create-function --function-name $FN --runtime python3.12 \
        --role arn:aws:iam::$ACCOUNT:role/timecapsule-dev-opener-role --handler lambda_function.lambda_handler \
        --timeout 10 --memory-size 128 --zip-file "fileb://$ZIP" --environment file:///tmp/fn-env.json \
        --vpc-config "SubnetIds=$PRIVATE_SUBNETS,SecurityGroupIds=$LAMBDA_SG" --tags "$TAGS_MAP" \
        --query FunctionArn --output text; then break; fi
    sleep 8
  done
  rm -f /tmp/fn-env.json
  aws lambda wait function-active-v2 --function-name $FN
  # Destination: after every SUCCESSFUL asynchronous invocation the Lambda service sends the invocation record
  # (with responsePayload) to the topic. No retries: the schedule calls the function again in a minute anyway.
  aws lambda put-function-event-invoke-config --function-name $FN --maximum-retry-attempts 0 \
    --maximum-event-age-in-seconds 60 \
    --destination-config "OnSuccess={Destination=$TOPIC_ARN}" --query DestinationConfig --output json
  # The scheduler role of ЛР5 (it stops the database) may also invoke this function.
  aws iam put-role-policy --role-name timecapsule-dev-scheduler-role --policy-name timecapsule-dev-invoke-opener \
    --policy-document "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Effect\":\"Allow\",\"Action\":\"lambda:InvokeFunction\",\"Resource\":\"$OPENER_ARN\"}]}"
  sleep 10   # the new policy needs a few seconds
  aws scheduler create-schedule --name timecapsule-dev-open-capsules --schedule-expression "rate(1 minute)" \
    --flexible-time-window Mode=OFF --description "TimeCapsule: open the capsules whose time has come" \
    --target "Arn=$OPENER_ARN,RoleArn=$SCHEDULER_ROLE,RetryPolicy={MaximumRetryAttempts=0}" --query ScheduleArn --output text
  ;;
code)
  build_zip timecapsule-opener
  aws lambda update-function-code --function-name $FN --zip-file "fileb://$ZIP" --query LastModified --output text
  ;;
pause|resume)
  STATE=ENABLED; [ "$1" = pause ] && STATE=DISABLED
  aws scheduler update-schedule --name timecapsule-dev-open-capsules --schedule-expression "rate(1 minute)" \
    --flexible-time-window Mode=OFF --state $STATE \
    --target "Arn=$OPENER_ARN,RoleArn=$SCHEDULER_ROLE,RetryPolicy={MaximumRetryAttempts=0}" --query ScheduleArn --output text
  ;;
*) echo "usage: $0 create|code|pause|resume"; exit 1 ;;
esac
