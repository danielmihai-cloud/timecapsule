#!/usr/bin/env bash
# Individual work, B2: Amazon SES for the real "capsule sealed" email.
#   SES_EMAIL=<sender address> ./01-ses.sh identity   sender address (SES sends a verification email; click the link in it), configuration set with
#                          CloudWatch counters, IAM policy timecapsule-dev-app-ses on the task role
#   ./01-ses.sh env        two new variables in the task definition (SES_FROM_ADDRESS, SES_CONFIGURATION_SET)
#   ./01-ses.sh status     verification, sandbox/quota, policy, variables
set -euo pipefail
source "$(dirname "$0")/common.sh"
case "${1:-}" in
identity)
  aws sesv2 create-email-identity --email-identity $SES_EMAIL --tags "$TAGS_SES" \
    --query '[IdentityType,VerifiedForSendingStatus]' --output text
  aws sesv2 create-configuration-set --configuration-set-name $SES_SET --tags "$TAGS_SES" \
    --reputation-options ReputationMetricsEnabled=true --sending-options SendingEnabled=true
  aws sesv2 create-configuration-set-event-destination --configuration-set-name $SES_SET --event-destination-name cloudwatch \
    --event-destination '{"Enabled":true,"MatchingEventTypes":["SEND","DELIVERY","BOUNCE","COMPLAINT","REJECT"],"CloudWatchDestination":{"DimensionConfigurations":[{"DimensionName":"event","DimensionValueSource":"MESSAGE_TAG","DefaultDimensionValue":"none"}]}}'
  # The application may only send from this one address (the condition), through this one configuration set.
  # identity/* because in the SES sandbox SES also checks the permission on the verified recipient identity.
  cat > /tmp/ses-policy.json <<JSON
{"Version":"2012-10-17","Statement":[{"Sid":"SendFromTheOneAddress","Effect":"Allow","Action":"ses:SendEmail",
  "Resource":["arn:aws:ses:$AWS_DEFAULT_REGION:$ACCOUNT:identity/*","arn:aws:ses:$AWS_DEFAULT_REGION:$ACCOUNT:configuration-set/$SES_SET"],
  "Condition":{"StringEquals":{"ses:FromAddress":"$SES_EMAIL"}}}]}
JSON
  aws iam create-policy --policy-name $SES_POLICY --description "TimeCapsule application sends email through Amazon SES from one address" \
    --tags $TAGS_KV --policy-document file:///tmp/ses-policy.json --query Policy.Arn --output text
  aws iam attach-role-policy --role-name $TASK_ROLE --policy-arn $SES_POLICY_ARN
  echo "Open the verification email in $SES_EMAIL and click the link, then run: ./01-ses.sh status"
  ;;
env)
  aws ecs describe-task-definition --task-definition $FAMILY --query taskDefinition --output json > /tmp/td.json
  jq --arg from "$SES_EMAIL" --arg set "$SES_SET" '(.containerDefinitions[] | select(.name == "app") | .environment) |=
      (map(select(.name != "SES_FROM_ADDRESS" and .name != "SES_CONFIGURATION_SET"))
       + [{name: "SES_FROM_ADDRESS", value: $from}, {name: "SES_CONFIGURATION_SET", value: $set}])
    | del(.taskDefinitionArn, .revision, .status, .requiresAttributes, .compatibilities, .registeredAt, .registeredBy)' \
    /tmp/td.json > /tmp/new-td.json
  NEW=$(aws ecs register-task-definition --cli-input-json file:///tmp/new-td.json --query taskDefinition.taskDefinitionArn --output text)
  echo "registered ${NEW##*/}"
  aws ecs update-service --cluster $CLUSTER --service $SERVICE --task-definition "$NEW" \
    --query 'service.deployments[].[status,rolloutState,taskDefinition]' --output text
  ;;
status)
  aws sesv2 get-email-identity --email-identity $SES_EMAIL --query '[VerifiedForSendingStatus,VerificationStatus]' --output text
  aws sesv2 get-account --query '[ProductionAccessEnabled,SendQuota.Max24HourSend,SendQuota.MaxSendRate,SendQuota.SentLast24Hours]' --output text
  aws iam list-attached-role-policies --role-name $TASK_ROLE --query 'AttachedPolicies[].PolicyName' --output text
  aws ecs describe-task-definition --task-definition $FAMILY \
    --query 'taskDefinition.[revision,containerDefinitions[0].environment[?starts_with(name, `SES_`)]]' --output json
  ;;
*) echo "usage: $0 identity|env|status"; exit 1 ;;
esac
