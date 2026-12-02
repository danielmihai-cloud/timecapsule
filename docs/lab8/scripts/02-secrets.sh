#!/usr/bin/env bash
# LR8, task 2: the two secrets of the task go to Parameter Store (SecureString): APP_KEY and the password of the
# database role timecapsule. ECS reads them with the execution role and gives them to the container as environment
# variables (the "secrets" block of the task definition), so they are not in the image and not in the task definition.
#   ./02-secrets.sh
set -euo pipefail
source "$(dirname "$0")/common.sh"
cd "$(dirname "$0")"
DB_ENDPOINT=$(aws rds describe-db-instances --db-instance-identifier timecapsule-dev-rds --query 'DBInstances[0].Endpoint.Address' --output text)
LAMBDA_SG=$(sg_id timecapsule-dev-lambda-sg)
ROLE_ARN=arn:aws:iam::$ACCOUNT:role/timecapsule-dev-mailer-role

APP_KEY="base64:$(openssl rand -base64 32)"
aws ssm put-parameter --name /timecapsule/dev/app-key --type SecureString --overwrite \
  --description "Laravel APP_KEY of the TimeCapsule containers" --value "$APP_KEY" --query Version --output text
aws ssm add-tags-to-resource --resource-type Parameter --resource-id /timecapsule/dev/app-key --tags $TAGS_KV

APP_PW=$(openssl rand -hex 16)
aws ssm put-parameter --name /timecapsule/dev/db-app-password --type SecureString --overwrite \
  --description "password of the database role timecapsule used by the TimeCapsule containers" --value "$APP_PW" --query Version --output text
aws ssm add-tags-to-resource --resource-type Parameter --resource-id /timecapsule/dev/db-app-password --tags $TAGS_KV

# The database is reachable only from the VPC: a temporary Lambda function sets the new password (as in ЛР7).
rm -rf /tmp/dbpassword && mkdir /tmp/dbpassword
python3 -m pip install --quiet --target /tmp/dbpassword "pg8000>=1.31,<2"
cp dbpassword/lambda_function.py /tmp/dbpassword/ && (cd /tmp/dbpassword && zip -q -r ../dbpassword.zip .)
ADMIN_PW=$(aws ssm get-parameter --name /timecapsule/dev/db-admin-password --with-decryption --query Parameter.Value --output text)
python3 - "$ADMIN_PW" "$APP_PW" "$DB_ENDPOINT" > /tmp/dbpassword-env.json <<'PY'
import json, sys
print(json.dumps({"Variables": {"ADMIN_PASSWORD": sys.argv[1], "APP_PASSWORD": sys.argv[2], "DB_HOST": sys.argv[3]}}))
PY
aws lambda create-function --function-name timecapsule-dev-dbpassword --runtime python3.12 --role "$ROLE_ARN" \
  --handler lambda_function.lambda_handler --timeout 30 --memory-size 128 --zip-file fileb:///tmp/dbpassword.zip \
  --environment file:///tmp/dbpassword-env.json --vpc-config "SubnetIds=$PRIVATE_SUBNETS,SecurityGroupIds=$LAMBDA_SG" \
  --tags "$TAGS_MAP" --query State --output text
rm -f /tmp/dbpassword-env.json
aws lambda wait function-active-v2 --function-name timecapsule-dev-dbpassword
aws lambda invoke --function-name timecapsule-dev-dbpassword --cli-read-timeout 60 /tmp/dbpassword-out.json \
  --query '[StatusCode,FunctionError]' --output text
cat /tmp/dbpassword-out.json; echo
aws lambda delete-function --function-name timecapsule-dev-dbpassword
aws logs delete-log-group --log-group-name /aws/lambda/timecapsule-dev-dbpassword || true
