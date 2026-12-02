#!/usr/bin/env bash
# LR7, part 2, task 6: role timecapsule_lambda in the database (least privilege for the Lambda functions).
# A temporary Lambda function in the VPC does it (the database is reachable only from there) and is deleted.
set -euo pipefail
source "$(dirname "$0")/common.sh"
cd "$(dirname "$0")"
ROLE_ARN=arn:aws:iam::$ACCOUNT:role/timecapsule-dev-mailer-role
LAMBDA_SG=$(sg_id timecapsule-dev-lambda-sg)

LAMBDA_PW=$(openssl rand -hex 16)
aws ssm put-parameter --name /timecapsule/dev/db-lambda-password --type SecureString --overwrite \
  --description "database role timecapsule_lambda used by the mailer and opener functions" \
  --value "$LAMBDA_PW" > /dev/null
aws ssm add-tags-to-resource --resource-type Parameter --resource-id /timecapsule/dev/db-lambda-password --tags $TAGS_KV

rm -rf /tmp/dbsetup && mkdir /tmp/dbsetup
python3 -m pip install --quiet --target /tmp/dbsetup "pg8000>=1.31,<2"
cp dbsetup/lambda_function.py /tmp/dbsetup/
(cd /tmp/dbsetup && zip -q -r ../dbsetup.zip .)

ADMIN_PW=$(aws ssm get-parameter --name /timecapsule/dev/db-admin-password --with-decryption --query Parameter.Value --output text)
python3 - "$ADMIN_PW" "$LAMBDA_PW" "$DB_ENDPOINT" > /tmp/dbsetup-env.json <<'PY'
import json, sys
print(json.dumps({"Variables": {"ADMIN_PASSWORD": sys.argv[1], "LAMBDA_PASSWORD": sys.argv[2], "DB_HOST": sys.argv[3]}}))
PY
for i in 1 2 3 4 5 6; do   # a new role needs a few seconds before Lambda can use it
  if aws lambda create-function --function-name timecapsule-dev-dbsetup --runtime python3.12 \
      --role "$ROLE_ARN" --handler lambda_function.lambda_handler --timeout 30 --memory-size 128 \
      --zip-file fileb:///tmp/dbsetup.zip --environment file:///tmp/dbsetup-env.json \
      --vpc-config "SubnetIds=$PRIVATE_SUBNETS,SecurityGroupIds=$LAMBDA_SG" --tags "$TAGS_MAP" \
      --query State --output text; then break; fi
  sleep 8
done
rm -f /tmp/dbsetup-env.json
aws lambda wait function-active-v2 --function-name timecapsule-dev-dbsetup
aws lambda invoke --function-name timecapsule-dev-dbsetup --cli-read-timeout 60 /tmp/dbsetup-out.json \
  --query '[StatusCode,FunctionError]' --output text
cat /tmp/dbsetup-out.json; echo
aws lambda delete-function --function-name timecapsule-dev-dbsetup
aws logs delete-log-group --log-group-name /aws/lambda/timecapsule-dev-dbsetup || true
echo "role timecapsule_lambda is ready; its password is in /timecapsule/dev/db-lambda-password"
