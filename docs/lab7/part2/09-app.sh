#!/usr/bin/env bash
# LR7, part 2, task 7: the application behind the load balancer, as at the end of LR6.
#   ./09-app.sh up        load balancer, target group, Auto Scaling group from the launch template (default version)
#   ./09-app.sh release   launch template version 2 (user data: EVENTS_TOPIC_ARN + deploy.sh) and an instance refresh
#   ./09-app.sh status    servers of the group and targets
#   ./09-app.sh down      delete the group, the load balancer and the target group
set -euo pipefail
source "$(dirname "$0")/common.sh"
cd "$(dirname "$0")"
TG=timecapsule-dev-tg; ALB=timecapsule-dev-alb; ASG=timecapsule-dev-asg; LT=timecapsule-dev-app-lt
ELB_TAGS="Key=Project,Value=timecapsule Key=Environment,Value=dev Key=Owner,Value=danielmihai Key=Lab,Value=lab7"
case "${1:-}" in
up)
  TG_ARN=$(aws elbv2 create-target-group --name $TG --protocol HTTP --port 80 --vpc-id $VPC --target-type instance \
    --health-check-protocol HTTP --health-check-path /health --health-check-interval-seconds 10 \
    --health-check-timeout-seconds 5 --healthy-threshold-count 2 --unhealthy-threshold-count 2 --matcher HttpCode=200 \
    --tags Key=Name,Value=$TG $ELB_TAGS --query 'TargetGroups[0].TargetGroupArn' --output text)
  aws elbv2 modify-target-group-attributes --target-group-arn $TG_ARN \
    --attributes Key=deregistration_delay.timeout_seconds,Value=30 --query 'Attributes[0].Value' --output text
  ALB_ARN=$(aws elbv2 create-load-balancer --name $ALB --type application --scheme internet-facing \
    --subnets ${PUBLIC_SUBNETS//,/ } --security-groups "$(sg_id timecapsule-dev-alb-sg)" \
    --tags Key=Name,Value=$ALB $ELB_TAGS --query 'LoadBalancers[0].LoadBalancerArn' --output text)
  aws elbv2 create-listener --load-balancer-arn $ALB_ARN --protocol HTTP --port 80 \
    --default-actions Type=forward,TargetGroupArn=$TG_ARN --query 'Listeners[0].Port' --output text
  aws autoscaling create-auto-scaling-group --auto-scaling-group-name $ASG \
    --launch-template "LaunchTemplateName=$LT,Version=\$Default" --min-size 2 --desired-capacity 2 --max-size 4 \
    --vpc-zone-identifier "$PUBLIC_SUBNETS" --target-group-arns $TG_ARN \
    --health-check-type ELB --health-check-grace-period 300 \
    --tags "ResourceId=$ASG,ResourceType=auto-scaling-group,Key=Name,Value=$ASG,PropagateAtLaunch=false" \
           "ResourceId=$ASG,ResourceType=auto-scaling-group,Key=Project,Value=timecapsule,PropagateAtLaunch=true" \
           "ResourceId=$ASG,ResourceType=auto-scaling-group,Key=Environment,Value=dev,PropagateAtLaunch=true" \
           "ResourceId=$ASG,ResourceType=auto-scaling-group,Key=Owner,Value=danielmihai,PropagateAtLaunch=true" \
           "ResourceId=$ASG,ResourceType=auto-scaling-group,Key=Lab,Value=lab7,PropagateAtLaunch=true"
  LABEL="${ALB_ARN#*loadbalancer/}/targetgroup/${TG_ARN##*targetgroup/}"
  aws autoscaling put-scaling-policy --auto-scaling-group-name $ASG --policy-name timecapsule-dev-requests-per-target \
    --policy-type TargetTrackingScaling --estimated-instance-warmup 60 --query PolicyARN --output text \
    --target-tracking-configuration "{\"PredefinedMetricSpecification\":{\"PredefinedMetricType\":\"ALBRequestCountPerTarget\",\"ResourceLabel\":\"$LABEL\"},\"TargetValue\":50}" >/dev/null
  echo "Application: http://$(aws elbv2 describe-load-balancers --names $ALB --query 'LoadBalancers[0].DNSName' --output text)/"
  ;;
release)
  VERSION=$(aws ec2 create-launch-template-version --launch-template-name $LT --source-version 1 \
    --version-description "lab7: EVENTS_TOPIC_ARN and deploy.sh in user data" \
    --launch-template-data "{\"UserData\":\"$(base64 -w0 userdata.sh)\"}" \
    --query 'LaunchTemplateVersion.VersionNumber' --output text)
  aws ec2 modify-launch-template --launch-template-name $LT --default-version "$VERSION" --query 'LaunchTemplate.DefaultVersionNumber' --output text
  aws autoscaling start-instance-refresh --auto-scaling-group-name $ASG \
    --preferences '{"MinHealthyPercentage":50,"InstanceWarmup":120}' --query InstanceRefreshId --output text
  ;;
status)
  aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names $ASG \
    --query 'AutoScalingGroups[0].Instances[].[InstanceId,AvailabilityZone,LifecycleState,HealthStatus,LaunchTemplate.Version]' --output text
  aws autoscaling describe-instance-refreshes --auto-scaling-group-name $ASG \
    --query 'InstanceRefreshes[0].[Status,PercentageComplete]' --output text || true
  aws elbv2 describe-target-health --target-group-arn "$(aws elbv2 describe-target-groups --names $TG --query 'TargetGroups[0].TargetGroupArn' --output text)" \
    --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State]' --output text
  ;;
down)
  aws autoscaling delete-auto-scaling-group --auto-scaling-group-name $ASG --force-delete
  while aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names $ASG --query 'AutoScalingGroups[0].AutoScalingGroupName' --output text | grep -q $ASG; do sleep 10; done
  aws elbv2 delete-load-balancer --load-balancer-arn "$(aws elbv2 describe-load-balancers --names $ALB --query 'LoadBalancers[0].LoadBalancerArn' --output text)"
  sleep 20
  aws elbv2 delete-target-group --target-group-arn "$(aws elbv2 describe-target-groups --names $TG --query 'TargetGroups[0].TargetGroupArn' --output text)"
  ;;
*) echo "usage: $0 up | release | status | down"; exit 1 ;;
esac
