#!/usr/bin/env bash
# Releases one image to the ECS service (called by .github/workflows/ci.yml, needs AWS credentials):
#   1. a new revision of the task definition with the new image (everything else stays as it was),
#   2. the database migrations in one separate task with the same image, before any web task gets the new code,
#   3. the service update with the new revision, then waiting for the outcome: COMPLETED = released, FAILED = the
#      circuit breaker stopped the release and ECS went back to the previous revision (the exit code is 1).
# Variables: IMAGE (full image name with tag), CLUSTER, SERVICE, FAMILY.
set -euo pipefail
: "${IMAGE:?}" "${CLUSTER:?}" "${SERVICE:?}" "${FAMILY:?}"

echo "::group::1. Task definition with the image $IMAGE"
aws ecs describe-task-definition --task-definition "$FAMILY" --query taskDefinition --output json > /tmp/td.json
jq --arg image "$IMAGE" '(.containerDefinitions[] | select(.name == "app") | .image) = $image
  | del(.taskDefinitionArn, .revision, .status, .requiresAttributes, .compatibilities, .registeredAt, .registeredBy)' \
  /tmp/td.json > /tmp/new-td.json
NEW=$(aws ecs register-task-definition --cli-input-json file:///tmp/new-td.json --query taskDefinition.taskDefinitionArn --output text)
echo "registered ${NEW##*/}"
echo "::endgroup::"

echo "::group::2. Database migrations (one-off task)"
NETWORK=$(aws ecs describe-services --cluster "$CLUSTER" --services "$SERVICE" --query 'services[0].networkConfiguration' --output json)
TASK=$(aws ecs run-task --cluster "$CLUSTER" --task-definition "$NEW" --launch-type FARGATE --count 1 \
  --network-configuration "$NETWORK" \
  --overrides '{"containerOverrides":[{"name":"app","command":["php","artisan","migrate","--force","--seed"]}]}' \
  --query 'tasks[0].taskArn' --output text)
echo "migration task ${TASK##*/}"
aws ecs wait tasks-stopped --cluster "$CLUSTER" --tasks "$TASK"
CODE=$(aws ecs describe-tasks --cluster "$CLUSTER" --tasks "$TASK" --query 'tasks[0].containers[0].exitCode' --output text)
aws logs get-log-events --log-group-name "/ecs/$SERVICE" --log-stream-name "app/app/${TASK##*/}" \
  --query 'events[].message' --output text | tr '\t' '\n' || true
if [ "$CODE" != "0" ]; then
  echo "::error::migrations failed (exit code $CODE), the service is not touched"
  exit 1
fi
echo "::endgroup::"

echo "::group::3. Service update"
aws ecs update-service --cluster "$CLUSTER" --service "$SERVICE" --task-definition "$NEW" \
  --query 'service.deployments[].[status,rolloutState,taskDefinition]' --output text
for i in $(seq 1 60); do
  sleep 15
  STATE=$(aws ecs describe-services --cluster "$CLUSTER" --services "$SERVICE" \
    --query "services[0].deployments[?taskDefinition=='$NEW'] | [0].[rolloutState,runningCount,desiredCount]" --output text)
  echo "$(date -u +%H:%M:%S) rollout: $STATE"
  case "$STATE" in
    COMPLETED*) echo "::endgroup::"; echo "Released: $IMAGE"; exit 0 ;;
    FAILED*|None*)
      echo "::endgroup::"
      echo "Service events:"
      aws ecs describe-services --cluster "$CLUSTER" --services "$SERVICE" --query 'services[0].events[:8].message' --output text | tr '\t' '\n'
      echo "::error::the release failed, ECS went back to the previous version (circuit breaker)"
      exit 1 ;;
  esac
done
echo "::error::the release did not finish in 15 minutes"
exit 1
