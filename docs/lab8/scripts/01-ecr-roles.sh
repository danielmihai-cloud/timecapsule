#!/usr/bin/env bash
# LR8, tasks 1-3: the image repository and the three IAM roles (execution role, task role, pipeline role).
#   ./01-ecr-roles.sh
set -euo pipefail
source "$(dirname "$0")/common.sh"

# --- Amazon ECR: private repository, tags cannot be overwritten (immutable), scan on push -----------------------
aws ecr create-repository --repository-name $ECR_REPO --image-tag-mutability IMMUTABLE \
  --image-scanning-configuration scanOnPush=true --tags $TAGS_KV --query 'repository.repositoryName' --output text
aws ecr put-lifecycle-policy --repository-name $ECR_REPO --query repositoryName --output text --lifecycle-policy-text \
  '{"rules":[{"rulePriority":1,"description":"keep the last 20 images","selection":{"tagStatus":"any","countType":"imageCountMoreThan","countNumber":20},"action":{"type":"expire"}}]}'

# --- Execution role: used by the ECS service itself (pull the image, write logs, read the two secrets) -----------
TRUST_ECS='{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ecs-tasks.amazonaws.com"},"Action":"sts:AssumeRole"}]}'
aws iam create-role --role-name $EXEC_ROLE --assume-role-policy-document "$TRUST_ECS" --tags $TAGS_KV \
  --description "ECS execution role of TimeCapsule: image, logs, secrets" --query Role.Arn --output text
aws iam attach-role-policy --role-name $EXEC_ROLE --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy
aws iam put-role-policy --role-name $EXEC_ROLE --policy-name timecapsule-dev-read-secrets --policy-document \
  "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Effect\":\"Allow\",\"Action\":\"ssm:GetParameters\",\"Resource\":[\"arn:aws:ssm:$AWS_DEFAULT_REGION:$ACCOUNT:parameter/timecapsule/dev/db-app-password\",\"arn:aws:ssm:$AWS_DEFAULT_REGION:$ACCOUNT:parameter/timecapsule/dev/app-key\"]}]}"

# --- Task role: used by the application code (S3, DynamoDB sessions, SNS events): the same rights as timecapsule-dev-app-role
aws iam create-role --role-name $TASK_ROLE --assume-role-policy-document "$TRUST_ECS" --tags $TAGS_KV \
  --description "Rights of the TimeCapsule code in ECS: S3, DynamoDB sessions, SNS events" --query Role.Arn --output text
for arn in $(aws iam list-attached-role-policies --role-name timecapsule-dev-app-role --query 'AttachedPolicies[].PolicyArn' --output text); do
  case $arn in
    *AmazonSSMManagedInstanceCore*|*CloudWatchAgent*) ;;       # rights of an EC2 server, not of the application
    *) aws iam attach-role-policy --role-name $TASK_ROLE --policy-arn "$arn"; echo "attached $arn" ;;
  esac
done
for name in $(aws iam list-role-policies --role-name timecapsule-dev-app-role --query 'PolicyNames[]' --output text); do
  aws iam get-role-policy --role-name timecapsule-dev-app-role --policy-name "$name" --query PolicyDocument > /tmp/inline.json
  aws iam put-role-policy --role-name $TASK_ROLE --policy-name "$name" --policy-document file:///tmp/inline.json; echo "copied inline $name"
done

# --- Pipeline: GitHub OIDC provider and a role that only the main branch of the repository can assume ---------------
aws iam create-open-id-connect-provider --url https://token.actions.githubusercontent.com --client-id-list sts.amazonaws.com \
  --tags $TAGS_KV --query OpenIDConnectProviderArn --output text || echo "(provider already exists)"
# The "sub" claim of the GitHub token names the repository and the branch. Newer GitHub accounts put the immutable
# numeric ids of the owner and of the repository into it (repo:<owner>@<id>/<repo>@<id>:ref:...), so the ids are read first.
read -r OWNER_ID REPO_ID < <(curl -s https://api.github.com/repos/$GITHUB_REPO | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["owner"]["id"], d["id"])')
SUB="repo:${GITHUB_REPO%/*}@$OWNER_ID/${GITHUB_REPO#*/}@$REPO_ID:ref:refs/heads/main"
cat > /tmp/pipeline-trust.json <<JSON
{"Version":"2012-10-17","Statement":[{"Effect":"Allow",
  "Principal":{"Federated":"arn:aws:iam::$ACCOUNT:oidc-provider/token.actions.githubusercontent.com"},
  "Action":"sts:AssumeRoleWithWebIdentity",
  "Condition":{"StringEquals":{"token.actions.githubusercontent.com:aud":"sts.amazonaws.com",
                               "token.actions.githubusercontent.com:sub":"$SUB"}}}]}
JSON
aws iam create-role --role-name $PIPELINE_ROLE --assume-role-policy-document file:///tmp/pipeline-trust.json --tags $TAGS_KV \
  --description "GitHub Actions of $GITHUB_REPO (branch main): push the image, release to ECS" --query Role.Arn --output text
cat > /tmp/pipeline-policy.json <<JSON
{"Version":"2012-10-17","Statement":[
 {"Sid":"EcrLogin","Effect":"Allow","Action":"ecr:GetAuthorizationToken","Resource":"*"},
 {"Sid":"EcrPush","Effect":"Allow","Action":["ecr:BatchCheckLayerAvailability","ecr:InitiateLayerUpload","ecr:UploadLayerPart","ecr:CompleteLayerUpload","ecr:PutImage","ecr:BatchGetImage","ecr:GetDownloadUrlForLayer","ecr:DescribeImages"],
  "Resource":"arn:aws:ecr:$AWS_DEFAULT_REGION:$ACCOUNT:repository/$ECR_REPO"},
 {"Sid":"EcsRead","Effect":"Allow","Action":["ecs:DescribeTaskDefinition","ecs:RegisterTaskDefinition","ecs:DescribeServices","ecs:DescribeTasks"],"Resource":"*"},
 {"Sid":"EcsRelease","Effect":"Allow","Action":["ecs:UpdateService"],"Resource":"arn:aws:ecs:$AWS_DEFAULT_REGION:$ACCOUNT:service/$CLUSTER/$SERVICE"},
 {"Sid":"EcsMigrate","Effect":"Allow","Action":["ecs:RunTask"],"Resource":"arn:aws:ecs:$AWS_DEFAULT_REGION:$ACCOUNT:task-definition/$FAMILY:*"},
 {"Sid":"PassRolesToEcs","Effect":"Allow","Action":"iam:PassRole",
  "Resource":["arn:aws:iam::$ACCOUNT:role/$EXEC_ROLE","arn:aws:iam::$ACCOUNT:role/$TASK_ROLE"],
  "Condition":{"StringEquals":{"iam:PassedToService":"ecs-tasks.amazonaws.com"}}},
 {"Sid":"ReadMigrationLog","Effect":"Allow","Action":"logs:GetLogEvents","Resource":"arn:aws:logs:$AWS_DEFAULT_REGION:$ACCOUNT:log-group:$LOG_GROUP:*"}
]}
JSON
aws iam put-role-policy --role-name $PIPELINE_ROLE --policy-name timecapsule-dev-github-actions --policy-document file:///tmp/pipeline-policy.json
echo "pipeline role: arn:aws:iam::$ACCOUNT:role/$PIPELINE_ROLE  (put it into the GitHub secret AWS_ROLE_ARN)"
