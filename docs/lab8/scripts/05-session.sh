#!/usr/bin/env bash
# LR8: end and start of a working session (the service and the load balancer are paid by the hour).
#   ./05-session.sh down   Desired tasks = 0 and the load balancer is deleted
#   ./05-session.sh up     the load balancer is created again (same target group), Desired tasks = 2
set -euo pipefail
source "$(dirname "$0")/common.sh"
ALB=timecapsule-dev-alb; NEW_TG=timecapsule-dev-ecs-tg
case "${1:-}" in
down)
  aws ecs update-service --cluster $CLUSTER --service $SERVICE --desired-count 0 --query 'service.[serviceName,desiredCount]' --output text
  aws elbv2 delete-load-balancer --load-balancer-arn "$(aws elbv2 describe-load-balancers --names $ALB --query 'LoadBalancers[0].LoadBalancerArn' --output text)"
  ;;
up)
  ALB_ARN=$(aws elbv2 create-load-balancer --name $ALB --type application --scheme internet-facing \
    --subnets ${PUBLIC_SUBNETS//,/ } --security-groups "$(sg_id timecapsule-dev-alb-sg)" \
    --tags Key=Name,Value=$ALB $TAGS_KV --query 'LoadBalancers[0].LoadBalancerArn' --output text)
  aws elbv2 create-listener --load-balancer-arn "$ALB_ARN" --protocol HTTP --port 80 \
    --default-actions Type=forward,TargetGroupArn="$(aws elbv2 describe-target-groups --names $NEW_TG --query 'TargetGroups[0].TargetGroupArn' --output text)" \
    --query 'Listeners[0].Port' --output text
  aws ecs update-service --cluster $CLUSTER --service $SERVICE --desired-count 2 --query 'service.[serviceName,desiredCount]' --output text
  echo "http://$(aws elbv2 describe-load-balancers --names $ALB --query 'LoadBalancers[0].DNSName' --output text)/"
  ;;
*) echo "usage: $0 down | up" >&2; exit 1 ;;
esac
