#!/usr/bin/env bash
# Individual work, B4: break and repair access to SES.
#   ./02-break.sh policy    detach the policy from the task role: ses:SendEmail -> AccessDenied
#   ./02-break.sh address   the task sends from an address that is not verified (the policy condition denies it)
#   ./02-break.sh fix-policy  attach the policy again (repair after the first scenario)
#   ./02-break.sh repair    put everything back (policy and address)
set -euo pipefail
source "$(dirname "$0")/common.sh"
set_from() {  # set_from <address>: new task definition revision with another SES_FROM_ADDRESS
  aws ecs describe-task-definition --task-definition $FAMILY --query taskDefinition --output json > /tmp/td.json
  jq --arg from "$1" '(.containerDefinitions[] | select(.name == "app") | .environment[] | select(.name == "SES_FROM_ADDRESS") | .value) = $from
    | del(.taskDefinitionArn, .revision, .status, .requiresAttributes, .compatibilities, .registeredAt, .registeredBy)' /tmp/td.json > /tmp/new-td.json
  NEW=$(aws ecs register-task-definition --cli-input-json file:///tmp/new-td.json --query taskDefinition.taskDefinitionArn --output text)
  aws ecs update-service --cluster $CLUSTER --service $SERVICE --task-definition "$NEW" --query 'service.deployments[0].rolloutState' --output text
}
case "${1:-}" in
policy)  aws iam detach-role-policy --role-name $TASK_ROLE --policy-arn $SES_POLICY_ARN; echo "policy detached" ;;
address) set_from "nobody@example.invalid" ;;
fix-policy) aws iam attach-role-policy --role-name $TASK_ROLE --policy-arn $SES_POLICY_ARN; echo "policy attached" ;;
repair)
  aws iam attach-role-policy --role-name $TASK_ROLE --policy-arn $SES_POLICY_ARN
  set_from "$SES_EMAIL"
  ;;
*) echo "usage: $0 policy|address|fix-policy|repair"; exit 1 ;;
esac
