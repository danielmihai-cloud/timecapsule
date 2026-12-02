# LR7, part 2: common settings of the scripts (sourced, not run).
export AWS_DEFAULT_REGION=eu-central-1
export AWS_PAGER=""
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
TOPIC_ARN=arn:aws:sns:$AWS_DEFAULT_REGION:$ACCOUNT:timecapsule-dev-events
QUEUE_ARN=arn:aws:sqs:$AWS_DEFAULT_REGION:$ACCOUNT:timecapsule-dev-mail
DLQ_ARN=arn:aws:sqs:$AWS_DEFAULT_REGION:$ACCOUNT:timecapsule-dev-mail-dlq
DB_ENDPOINT=timecapsule-dev-rds.c3k0eommiqg3.eu-central-1.rds.amazonaws.com
# Tags of the course (ЛР3): Name, Project, Environment, Owner, Lab.
TAGS_MAP="Project=timecapsule,Environment=dev,Owner=danielmihai,Lab=lab7"                   # SQS, Lambda
TAGS_KV="Key=Project,Value=timecapsule Key=Environment,Value=dev Key=Owner,Value=danielmihai Key=Lab,Value=lab7"  # SNS, IAM, SSM
ec2_tags() {  # ec2_tags <resource-type> <Name>
  echo "ResourceType=$1,Tags=[{Key=Name,Value=$2},{Key=Project,Value=timecapsule},{Key=Environment,Value=dev},{Key=Owner,Value=danielmihai},{Key=Lab,Value=lab7}]"
}
VPC=$(aws ec2 describe-vpcs --filters Name=tag:Name,Values=timecapsule-dev-vpc --query 'Vpcs[0].VpcId' --output text)
PRIVATE_SUBNETS=$(aws ec2 describe-subnets --filters "Name=tag:Name,Values=timecapsule-dev-private-*" "Name=vpc-id,Values=$VPC" \
  --query 'Subnets[].SubnetId' --output text | tr '\t' ',')
PUBLIC_SUBNETS=$(aws ec2 describe-subnets --filters "Name=tag:Name,Values=timecapsule-dev-public-*" "Name=vpc-id,Values=$VPC" \
  --query 'Subnets[].SubnetId' --output text | tr '\t' ',')
sg_id() { aws ec2 describe-security-groups --filters "Name=group-name,Values=$1" "Name=vpc-id,Values=$VPC" \
  --query 'SecurityGroups[0].GroupId' --output text; }
