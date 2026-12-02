#!/usr/bin/env bash
# LR7, task 6: sends the same message twice into the queue timecapsule-dev-mail (without the app)
# and shows how many notifications the mailer function created.
#   ./10-duplicate.sh <capsule-id>
# The capsule must exist (the notification table refers to it). The title in the message is
# different from the real one, so the text of the notification is new and the result is clean:
# one row means the second copy was recognised as a duplicate.
set -euo pipefail
source "$(dirname "$0")/common.sh"
cd "$(dirname "$0")"
ID=${1:?usage: $0 <capsule-id>}
TITLE="LR7 duplicate test"

QUEUE_URL=$(aws sqs get-queue-url --queue-name timecapsule-dev-mail --query QueueUrl --output text)
RECIPIENT=$(./08-dbquery.sh "SELECT recipient FROM notifications WHERE capsule_id=$ID LIMIT 1" | tail -1)
USER_ID=$(./08-dbquery.sh "SELECT user_id FROM capsules WHERE id=$ID" | tail -1)

# One message: the same eventId and the same body both times.
python3 - "$ID" "$USER_ID" "$RECIPIENT" "$TITLE" > /tmp/dup-body.json <<'PY'
import json, sys, uuid
capsule_id, user_id, recipient, title = sys.argv[1:5]
print(json.dumps({
    "event": "capsule.sealed", "version": 1, "eventId": str(uuid.uuid4()),
    "occurredAt": "2026-12-02T09:00:00Z", "capsuleId": int(capsule_id), "userId": int(user_id),
    "recipient": recipient, "title": title, "openAt": "2026-12-24T10:00:00Z",
}))
PY

echo "== notifications with this text before: $(./08-dbquery.sh "SELECT count(*) FROM notifications WHERE capsule_id=$ID AND message LIKE '%$TITLE%'" | tail -1)"
for i in 1 2; do
  aws sqs send-message --queue-url "$QUEUE_URL" --message-body file:///tmp/dup-body.json --query MessageId --output text
done
echo "-- waiting for the mailer (MAIL_DELAY_SECONDS + start) ..."
sleep 25
echo "== notifications with this text after two identical messages:"
./08-dbquery.sh "SELECT id, capsule_id, left(message, 60) AS message FROM notifications WHERE capsule_id=$ID AND message LIKE '%$TITLE%'"
echo "== mailer log:"
aws logs tail /aws/lambda/timecapsule-dev-mailer --since 3m --format short | grep -E "sealed capsule=$ID" || true
