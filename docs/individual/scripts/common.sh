# Individual work (variant B, Amazon SES): common settings of the scripts (sourced, not run).
export AWS_DEFAULT_REGION=eu-central-1
export AWS_PAGER=""
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
CLUSTER=timecapsule-dev-cluster
SERVICE=timecapsule-dev-app
FAMILY=timecapsule-dev-app
TASK_ROLE=timecapsule-dev-ecs-task-role
: "${SES_EMAIL:?set SES_EMAIL=<the sender address verified in SES> before running the scripts}"
export SES_EMAIL                              # the one verified sender; in the sandbox the recipients must be verified too
SES_SET=timecapsule-dev-ses                   # configuration set: delivery counters in CloudWatch
SES_POLICY=timecapsule-dev-app-ses            # IAM policy of the application
SES_POLICY_ARN=arn:aws:iam::$ACCOUNT:policy/$SES_POLICY
# Tags of the course (ЛР3): Name, Project, Environment, Owner, Lab.
TAGS_KV="Key=Project,Value=timecapsule Key=Environment,Value=dev Key=Owner,Value=danielmihai Key=Lab,Value=individual"
TAGS_SES='[{"Key":"Project","Value":"timecapsule"},{"Key":"Environment","Value":"dev"},{"Key":"Owner","Value":"danielmihai"},{"Key":"Lab","Value":"individual"}]'
