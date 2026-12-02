# LR8: common settings of the scripts (sourced, not run).
export AWS_DEFAULT_REGION=eu-central-1
export AWS_PAGER=""
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
REGISTRY=$ACCOUNT.dkr.ecr.$AWS_DEFAULT_REGION.amazonaws.com
ECR_REPO=timecapsule-dev-app
CLUSTER=timecapsule-dev-cluster
SERVICE=timecapsule-dev-app
FAMILY=timecapsule-dev-app
LOG_GROUP=/ecs/timecapsule-dev-app
GITHUB_REPO=danielmihai-cloud/timecapsule
EXEC_ROLE=timecapsule-dev-ecs-exec-role
TASK_ROLE=timecapsule-dev-ecs-task-role
PIPELINE_ROLE=timecapsule-dev-github-actions-role
# Tags of the course (ЛР3): Name, Project, Environment, Owner, Lab.
TAGS_KV="Key=Project,Value=timecapsule Key=Environment,Value=dev Key=Owner,Value=danielmihai Key=Lab,Value=lab8"        # IAM, SSM, ELB, ECR
TAGS_ECS="key=Project,value=timecapsule key=Environment,value=dev key=Owner,value=danielmihai key=Lab,value=lab8"      # ECS
TAGS_MAP="Project=timecapsule,Environment=dev,Owner=danielmihai,Lab=lab8"                                             # Lambda, CloudWatch Logs
ec2_tags() {  # ec2_tags <resource-type> <Name>
  echo "ResourceType=$1,Tags=[{Key=Name,Value=$2},{Key=Project,Value=timecapsule},{Key=Environment,Value=dev},{Key=Owner,Value=danielmihai},{Key=Lab,Value=lab8}]"
}
VPC=$(aws ec2 describe-vpcs --filters Name=tag:Name,Values=timecapsule-dev-vpc --query 'Vpcs[0].VpcId' --output text)
PRIVATE_SUBNETS=$(aws ec2 describe-subnets --filters "Name=tag:Name,Values=timecapsule-dev-private-*" "Name=vpc-id,Values=$VPC" \
  --query 'Subnets[].SubnetId' --output text | tr '\t' ',')
PUBLIC_SUBNETS=$(aws ec2 describe-subnets --filters "Name=tag:Name,Values=timecapsule-dev-public-*" "Name=vpc-id,Values=$VPC" \
  --query 'Subnets[].SubnetId' --output text | tr '\t' ',')
sg_id() { aws ec2 describe-security-groups --filters "Name=group-name,Values=$1" "Name=vpc-id,Values=$VPC" \
  --query 'SecurityGroups[0].GroupId' --output text; }
