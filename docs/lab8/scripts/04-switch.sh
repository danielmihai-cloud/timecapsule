#!/usr/bin/env bash
# LR8, task 2: switch the load balancer from the Auto Scaling group (ЛР6) to the ECS service and delete the group.
#   ./04-switch.sh to-ecs     the listener sends 100 % of the traffic to the ECS target group
#   ./04-switch.sh delete-asg delete the Auto Scaling group of ЛР6 and its target group
set -euo pipefail
source "$(dirname "$0")/common.sh"
ALB=timecapsule-dev-alb; OLD_TG=timecapsule-dev-tg; NEW_TG=timecapsule-dev-ecs-tg; ASG=timecapsule-dev-asg
ALB_ARN=$(aws elbv2 describe-load-balancers --names $ALB --query 'LoadBalancers[0].LoadBalancerArn' --output text)
LISTENER=$(aws elbv2 describe-listeners --load-balancer-arn "$ALB_ARN" --query 'Listeners[0].ListenerArn' --output text)
NEW_TG_ARN=$(aws elbv2 describe-target-groups --names $NEW_TG --query 'TargetGroups[0].TargetGroupArn' --output text)
case "${1:-}" in
to-ecs)
  aws elbv2 modify-listener --listener-arn "$LISTENER" --default-actions Type=forward,TargetGroupArn="$NEW_TG_ARN" \
    --query 'Listeners[0].DefaultActions[0].TargetGroupArn' --output text | sed 's#.*:targetgroup/#targetgroup/#'
  echo "http://$(aws elbv2 describe-load-balancers --names $ALB --query 'LoadBalancers[0].DNSName' --output text)/"
  ;;
delete-asg)
  aws autoscaling delete-auto-scaling-group --auto-scaling-group-name $ASG --force-delete
  while aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names $ASG --query 'AutoScalingGroups[0].AutoScalingGroupName' --output text | grep -q $ASG; do sleep 10; done
  aws elbv2 delete-target-group --target-group-arn "$(aws elbv2 describe-target-groups --names $OLD_TG --query 'TargetGroups[0].TargetGroupArn' --output text)"
  echo "Auto Scaling group $ASG and target group $OLD_TG deleted"
  ;;
*) echo "usage: $0 to-ecs | delete-asg" >&2; exit 1 ;;
esac
