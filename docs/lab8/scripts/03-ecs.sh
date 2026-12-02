#!/usr/bin/env bash
# LR8, task 2: TimeCapsule as an ECS service on Fargate behind the existing load balancer.
#   ./03-ecs.sh create <image-tag>   cluster, logs, security group, target group (type IP), task definition, service
#   ./03-ecs.sh status               service, tasks, events and target health
#   ./03-ecs.sh stop-one             stops one task by hand (the service starts a new one)
set -euo pipefail
source "$(dirname "$0")/common.sh"
ALB=timecapsule-dev-alb
OLD_TG=timecapsule-dev-tg
NEW_TG=timecapsule-dev-ecs-tg
SG_NAME=timecapsule-dev-ecs-sg
case "${1:-}" in
create)
  TAG=${2:?usage: ./03-ecs.sh create <image-tag>}
  aws ecr describe-images --repository-name $ECR_REPO --image-ids imageTag=$TAG --query 'imageDetails[0].imageTags' --output text
  aws iam create-service-linked-role --aws-service-name ecs.amazonaws.com >/dev/null 2>&1 || true

  aws ecs create-cluster --cluster-name $CLUSTER --tags $TAGS_ECS --query cluster.clusterName --output text
  aws logs create-log-group --log-group-name $LOG_GROUP --tags "$TAGS_MAP"
  aws logs put-retention-policy --log-group-name $LOG_GROUP --retention-in-days 7

  # Security group of the tasks: HTTP only from the load balancer; the database opens port 5432 to it.
  ECS_SG=$(aws ec2 create-security-group --group-name $SG_NAME --vpc-id "$VPC" --description "TimeCapsule ECS tasks: HTTP from the load balancer" \
    --tag-specifications "$(ec2_tags security-group $SG_NAME)" --query GroupId --output text)
  aws ec2 authorize-security-group-ingress --group-id "$ECS_SG" --protocol tcp --port 80 \
    --source-group "$(sg_id timecapsule-dev-alb-sg)" --query 'SecurityGroupRules[0].SecurityGroupRuleId' --output text
  aws ec2 authorize-security-group-ingress --group-id "$(sg_id timecapsule-dev-rds-sg)" --protocol tcp --port 5432 \
    --source-group "$ECS_SG" --query 'SecurityGroupRules[0].SecurityGroupRuleId' --output text

  # Target group of type IP (Fargate tasks have their own addresses); the old group of instances stays until the switch.
  NEW_TG_ARN=$(aws elbv2 create-target-group --name $NEW_TG --protocol HTTP --port 80 --vpc-id "$VPC" --target-type ip \
    --health-check-protocol HTTP --health-check-path /health --health-check-interval-seconds 10 \
    --health-check-timeout-seconds 5 --healthy-threshold-count 2 --unhealthy-threshold-count 2 --matcher HttpCode=200 \
    --tags Key=Name,Value=$NEW_TG $TAGS_KV --query 'TargetGroups[0].TargetGroupArn' --output text)
  aws elbv2 modify-target-group-attributes --target-group-arn "$NEW_TG_ARN" \
    --attributes Key=deregistration_delay.timeout_seconds,Value=30 --query 'Attributes[0].Value' --output text
  # ECS needs a target group that belongs to a listener: give the new group weight 0 next to the old one.
  OLD_TG_ARN=$(aws elbv2 describe-target-groups --names $OLD_TG --query 'TargetGroups[0].TargetGroupArn' --output text)
  ALB_ARN=$(aws elbv2 describe-load-balancers --names $ALB --query 'LoadBalancers[0].LoadBalancerArn' --output text)
  LISTENER=$(aws elbv2 describe-listeners --load-balancer-arn "$ALB_ARN" --query 'Listeners[0].ListenerArn' --output text)
  aws elbv2 modify-listener --listener-arn "$LISTENER" --query 'Listeners[0].Port' --output text --default-actions \
    "[{\"Type\":\"forward\",\"ForwardConfig\":{\"TargetGroups\":[{\"TargetGroupArn\":\"$OLD_TG_ARN\",\"Weight\":100},{\"TargetGroupArn\":\"$NEW_TG_ARN\",\"Weight\":0}]}}]"

  ALB_DNS=$(aws elbv2 describe-load-balancers --names $ALB --query 'LoadBalancers[0].DNSName' --output text)
  TOPIC_ARN=arn:aws:sns:$AWS_DEFAULT_REGION:$ACCOUNT:timecapsule-dev-events
  python3 - "$ACCOUNT" "$REGISTRY/$ECR_REPO:$TAG" "$ALB_DNS" "$TOPIC_ARN" > /tmp/taskdef.json <<'PY'
import json, sys
account, image, alb_dns, topic = sys.argv[1:]
region = "eu-central-1"
env = {
    "APP_NAME": "TimeCapsule", "APP_ENV": "production", "APP_DEBUG": "false", "APP_URL": f"http://{alb_dns}",
    "LOG_CHANNEL": "stderr", "LOG_LEVEL": "info",
    "DB_CONNECTION": "pgsql", "DB_HOST": "db.timecapsule.internal", "DB_PORT": "5432",
    "DB_DATABASE": "timecapsule", "DB_USERNAME": "timecapsule", "DB_SSLMODE": "require",
    "SESSION_DRIVER": "dynamodb", "SESSION_LIFETIME": "120", "DYNAMODB_CACHE_TABLE": "timecapsule-dev-sessions",
    "CACHE_STORE": "file", "QUEUE_CONNECTION": "sync",
    "AUTH_ENABLED": "true", "MAIL_DELAY_SECONDS": "3", "MAX_UPLOAD_MB": "5",
    "S3_BUCKET": "timecapsule-dev-uploads-danielmihai", "AWS_REGION": region, "EVENTS_TOPIC_ARN": topic,
    "RUN_MIGRATIONS": "false",  # the pipeline migrates once, in a separate task
}
secrets = {
    "DB_PASSWORD": f"arn:aws:ssm:{region}:{account}:parameter/timecapsule/dev/db-app-password",
    "APP_KEY": f"arn:aws:ssm:{region}:{account}:parameter/timecapsule/dev/app-key",
}
print(json.dumps({
    "family": "timecapsule-dev-app",
    "networkMode": "awsvpc", "requiresCompatibilities": ["FARGATE"], "cpu": "256", "memory": "512",
    "runtimePlatform": {"cpuArchitecture": "X86_64", "operatingSystemFamily": "LINUX"},
    "executionRoleArn": f"arn:aws:iam::{account}:role/timecapsule-dev-ecs-exec-role",
    "taskRoleArn": f"arn:aws:iam::{account}:role/timecapsule-dev-ecs-task-role",
    "containerDefinitions": [{
        "name": "app", "image": image, "essential": True,
        "portMappings": [{"containerPort": 80, "protocol": "tcp"}],
        "environment": [{"name": k, "value": v} for k, v in env.items()],
        "secrets": [{"name": k, "valueFrom": v} for k, v in secrets.items()],
        "logConfiguration": {"logDriver": "awslogs", "options": {
            "awslogs-group": "/ecs/timecapsule-dev-app", "awslogs-region": region, "awslogs-stream-prefix": "app"}},
    }],
    "tags": [{"key": "Project", "value": "timecapsule"}, {"key": "Environment", "value": "dev"},
             {"key": "Owner", "value": "danielmihai"}, {"key": "Lab", "value": "lab8"}],
}))
PY
  aws ecs register-task-definition --cli-input-json file:///tmp/taskdef.json --query 'taskDefinition.[family,revision]' --output text

  # Service: two tasks in two zones, health check /health, circuit breaker with rollback.
  aws ecs create-service --cluster $CLUSTER --service-name $SERVICE --task-definition $FAMILY --desired-count 2 --launch-type FARGATE \
    --network-configuration "awsvpcConfiguration={subnets=[${PUBLIC_SUBNETS}],securityGroups=[$ECS_SG],assignPublicIp=ENABLED}" \
    --load-balancers "targetGroupArn=$NEW_TG_ARN,containerName=app,containerPort=80" \
    --health-check-grace-period-seconds 60 \
    --deployment-configuration "deploymentCircuitBreaker={enable=true,rollback=true},maximumPercent=200,minimumHealthyPercent=100" \
    --enable-ecs-managed-tags --propagate-tags SERVICE --tags $TAGS_ECS --query 'service.[serviceName,status,desiredCount]' --output text
  ;;
status)
  aws ecs describe-services --cluster $CLUSTER --services $SERVICE \
    --query 'services[0].[status,desiredCount,runningCount,pendingCount,deployments[].[status,rolloutState,taskDefinition]]' --output json
  aws ecs list-tasks --cluster $CLUSTER --service-name $SERVICE --query 'taskArns' --output text | tr '\t' '\n' | while read -r t; do
    [ -n "$t" ] && aws ecs describe-tasks --cluster $CLUSTER --tasks "$t" \
      --query 'tasks[0].[taskArn,availabilityZone,lastStatus,healthStatus,containers[0].image]' --output text | sed "s#arn:aws:ecs:[^/]*/##"
  done
  aws ecs describe-services --cluster $CLUSTER --services $SERVICE --query 'services[0].events[:8].[createdAt,message]' --output text
  aws elbv2 describe-target-health --target-group-arn "$(aws elbv2 describe-target-groups --names $NEW_TG --query 'TargetGroups[0].TargetGroupArn' --output text)" \
    --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State]' --output text
  ;;
stop-one)
  TASK=$(aws ecs list-tasks --cluster $CLUSTER --service-name $SERVICE --query 'taskArns[0]' --output text)
  aws ecs stop-task --cluster $CLUSTER --task "$TASK" --reason "LR8: stopped by hand" --query 'task.[taskArn,lastStatus]' --output text | sed "s#arn:aws:ecs:[^/]*/##"
  ;;
*) echo "usage: $0 create <image-tag> | status | stop-one" >&2; exit 1 ;;
esac
