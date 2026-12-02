#!/bin/bash
# LR7, task 7: user data of the launch template (version 2). Runs once on the first boot of every new server.
# The image is the one from LR6: it already has the code (/var/www/timecapsule), .env and ~/deploy.sh.
# The script adds the topic ARN to .env and releases the current main with the same deploy.sh as before.
exec > >(tee /var/log/lab7-userdata.log) 2>&1
set -eu
APP=/var/www/timecapsule
TOKEN=$(curl -s -X PUT http://169.254.169.254/latest/api/token -H 'X-aws-ec2-metadata-token-ttl-seconds: 60')
REGION=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/placement/region)
ACCOUNT=$(aws sts get-caller-identity --query Account --output text --region "$REGION")
# Append, do not rewrite: a rewrite would drop the "apache" group of .env (the problem of LR6).
grep -q '^EVENTS_TOPIC_ARN=' "$APP/.env" || printf '\nEVENTS_TOPIC_ARN=arn:aws:sns:%s:%s:timecapsule-dev-events\n' "$REGION" "$ACCOUNT" >> "$APP/.env"
DEPLOY=$(ls /home/*/deploy.sh | head -1)
sudo -H -u "$(stat -c %U "$DEPLOY")" bash "$DEPLOY"
