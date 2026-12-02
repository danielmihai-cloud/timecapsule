#!/usr/bin/env bash
# LR7, part 2, task 6 (network and database): Security Group of the Lambda functions, access to the
# database for this group, a new password of the database administrator (kept only in Parameter Store).
set -euo pipefail
source "$(dirname "$0")/common.sh"

LAMBDA_SG=$(aws ec2 create-security-group --group-name timecapsule-dev-lambda-sg \
  --description "Lambda functions of TimeCapsule (mailer, opener)" --vpc-id "$VPC" \
  --tag-specifications "$(ec2_tags security-group timecapsule-dev-lambda-sg)" --query GroupId --output text)
RDS_SG=$(sg_id timecapsule-dev-rds-sg)

# The functions need only the database: drop the default "all traffic" egress rule, keep 5432 to rds-sg.
aws ec2 revoke-security-group-egress --group-id "$LAMBDA_SG" \
  --ip-permissions 'IpProtocol=-1,IpRanges=[{CidrIp=0.0.0.0/0}]' > /dev/null
aws ec2 authorize-security-group-egress --group-id "$LAMBDA_SG" \
  --ip-permissions "IpProtocol=tcp,FromPort=5432,ToPort=5432,UserIdGroupPairs=[{GroupId=$RDS_SG,Description=PostgreSQL}]" > /dev/null
# The database accepts the Lambda functions, as it accepts the web servers (ЛР5).
aws ec2 authorize-security-group-ingress --group-id "$RDS_SG" \
  --ip-permissions "IpProtocol=tcp,FromPort=5432,ToPort=5432,UserIdGroupPairs=[{GroupId=$LAMBDA_SG,Description=Lambda functions (lab7)}]" > /dev/null
echo "lambda-sg=$LAMBDA_SG rds-sg=$RDS_SG"

# Nobody remembers the administrator password of the database (ЛР5): set a random one, never print it.
ADMIN_PW=$(openssl rand -hex 16)
aws ssm put-parameter --name /timecapsule/dev/db-admin-password --type SecureString --overwrite \
  --description "dbadmin of timecapsule-dev-rds, used only to create the role of the Lambda functions" \
  --value "$ADMIN_PW" > /dev/null
aws ssm add-tags-to-resource --resource-type Parameter --resource-id /timecapsule/dev/db-admin-password \
  --tags $TAGS_KV
aws rds modify-db-instance --db-instance-identifier timecapsule-dev-rds --master-user-password "$ADMIN_PW" \
  --apply-immediately --query 'DBInstance.DBInstanceStatus' --output text
sleep 20
aws rds wait db-instance-available --db-instance-identifier timecapsule-dev-rds
echo "database is available, password of dbadmin is in /timecapsule/dev/db-admin-password"
