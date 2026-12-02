#!/usr/bin/env bash
# LR7, part 2: what already exists (the network, the database, the servers). Read-only.
set -uo pipefail
R=eu-central-1
echo "== database"
aws rds describe-db-instances --db-instance-identifier timecapsule-dev-rds \
  --query 'DBInstances[0].[DBInstanceStatus,Endpoint.Address,DBName,MasterUsername,VpcSecurityGroups[0].VpcSecurityGroupId]' --output text
echo "== private subnets"
aws ec2 describe-subnets --filters "Name=tag:Name,Values=timecapsule-dev-private-*" \
  --query 'Subnets[].[SubnetId,AvailabilityZone,VpcId]' --output text
echo "== security groups"
aws ec2 describe-security-groups --filters "Name=group-name,Values=timecapsule-dev-*" \
  --query 'SecurityGroups[].[GroupName,GroupId]' --output text
echo "== auto scaling"
aws autoscaling describe-auto-scaling-groups \
  --query 'AutoScalingGroups[].[AutoScalingGroupName,MinSize,DesiredCapacity,MaxSize,LaunchTemplate.LaunchTemplateName,LaunchTemplate.Version]' --output text
echo "== instances"
aws ec2 describe-instances --filters "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query 'Reservations[].Instances[].[InstanceId,State.Name,Tags[?Key==`Name`]|[0].Value,PublicIpAddress,PrivateIpAddress]' --output text
echo "== load balancers / nat"
aws elbv2 describe-load-balancers --query 'LoadBalancers[].[LoadBalancerName,State.Code]' --output text
aws ec2 describe-nat-gateways --filter Name=state,Values=available,pending \
  --query 'NatGateways[].[NatGatewayId,State]' --output text
echo "== lambda / sns / sqs / schedules"
aws lambda list-functions --query 'Functions[].FunctionName' --output text
aws sns list-topics --query 'Topics[].TopicArn' --output text
aws sqs list-queues --query 'QueueUrls' --output text
aws scheduler list-schedules --query 'Schedules[].Name' --output text
echo "== iam"
aws iam list-attached-role-policies --role-name timecapsule-dev-app-role --query 'AttachedPolicies[].PolicyName' --output text
aws iam list-role-policies --role-name timecapsule-dev-app-role --output text
echo "== ami / launch template"
aws ec2 describe-images --owners self --query 'Images[].[ImageId,Name]' --output text
aws ec2 describe-launch-template-versions --launch-template-name timecapsule-dev-app-lt \
  --query 'LaunchTemplateVersions[].[VersionNumber,ImageId]' --output text
