#!/usr/bin/env bash
# Publishes one review to the topic lab7-reviews.
#   ./publish.sh <id> <rating> [text]     the rating goes into the body and into the attribute "rating"
#   NOATTR=1 ./publish.sh r-9 4 "text"    the same review without the attribute "rating"
set -euo pipefail
ID=$1; RATING=$2; TEXT=${3:-}
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
TOPIC_ARN=arn:aws:sns:eu-central-1:$ACCOUNT:lab7-reviews
if [ -n "$TEXT" ]; then
  BODY=$(printf '{"id": "%s", "rating": %s, "text": "%s"}' "$ID" "$RATING" "$TEXT")
else
  BODY=$(printf '{"id": "%s", "rating": %s}' "$ID" "$RATING")
fi
echo "$BODY"
if [ -n "${NOATTR:-}" ]; then
  aws sns publish --topic-arn "$TOPIC_ARN" --message "$BODY" --query MessageId --output text
else
  aws sns publish --topic-arn "$TOPIC_ARN" --message "$BODY" \
    --message-attributes "{\"rating\": {\"DataType\": \"Number\", \"StringValue\": \"$RATING\"}}" \
    --query MessageId --output text
fi
