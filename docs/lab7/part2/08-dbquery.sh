#!/usr/bin/env bash
# LR7, part 2: diagnostic function timecapsule-dev-dbquery (one SELECT in the database, from inside the VPC).
#   ./08-dbquery.sh create | "SELECT ..." | delete
set -euo pipefail
source "$(dirname "$0")/common.sh"
source "$(dirname "$0")/lib.sh"
cd "$(dirname "$0")"
FN=timecapsule-dev-dbquery
LAMBDA_SG=$(sg_id timecapsule-dev-lambda-sg)
case "${1:-}" in
create)
  rm -rf /tmp/dbquery && mkdir /tmp/dbquery
  python3 -m pip install --quiet --target /tmp/dbquery "pg8000>=1.31,<2"
  cp dbquery/lambda_function.py /tmp/dbquery/ && (cd /tmp/dbquery && zip -q -r ../dbquery.zip .)
  env_json
  aws lambda create-function --function-name $FN --runtime python3.12 \
    --role arn:aws:iam::$ACCOUNT:role/timecapsule-dev-mailer-role --handler lambda_function.lambda_handler \
    --timeout 15 --memory-size 128 --zip-file fileb:///tmp/dbquery.zip --environment file:///tmp/fn-env.json \
    --vpc-config "SubnetIds=$PRIVATE_SUBNETS,SecurityGroupIds=$LAMBDA_SG" --tags "$TAGS_MAP" --query State --output text
  rm -f /tmp/fn-env.json
  aws lambda wait function-active-v2 --function-name $FN
  ;;
delete)
  aws lambda delete-function --function-name $FN
  aws logs delete-log-group --log-group-name /aws/lambda/$FN || true
  ;;
SELECT*|select*)
  python3 -c 'import json,sys; print(json.dumps({"sql": sys.argv[1]}))' "$1" > /tmp/dbq-in.json
  aws lambda invoke --function-name $FN --cli-binary-format raw-in-base64-out --payload file:///tmp/dbq-in.json \
    /tmp/dbq-out.json --query FunctionError --output text | grep -v '^None$' || true
  python3 - <<'PY'
import json
out = json.load(open("/tmp/dbq-out.json"))
if "rows" not in out:
    print(out)
else:
    print(" | ".join(out["columns"]))
    for row in out["rows"]:
        print(" | ".join(row))
PY
  ;;
*) echo "usage: $0 create | \"SELECT ...\" | delete"; exit 1 ;;
esac
