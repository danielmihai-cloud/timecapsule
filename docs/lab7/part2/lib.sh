# LR7, part 2: helpers shared by 05-mailer.sh, 06-opener.sh and 08-dbquery.sh (sourced, not run).
# build_zip <repo-name>: clones (or updates) the repository of a function and builds function.zip with build.sh.
build_zip() {
  local dir="$HOME/$1"
  if [ -d "$dir/.git" ]; then git -C "$dir" pull -q; else git clone -q "https://github.com/danielmihai-cloud/$1" "$dir"; fi
  "$dir/build.sh"
  ZIP="$dir/function.zip"
}
# env_json <extra KEY=VALUE>...: environment of a function as JSON in /tmp/fn-env.json; the password of the database
# role is read from Parameter Store and never printed.
env_json() {
  local pw
  pw=$(aws ssm get-parameter --name /timecapsule/dev/db-lambda-password --with-decryption --query Parameter.Value --output text)
  python3 - "$DB_ENDPOINT" "$pw" "$@" > /tmp/fn-env.json <<'PY'
import json, sys
host, pw, *extra = sys.argv[1:]
env = {"DB_HOST": host, "DB_PORT": "5432", "DB_DATABASE": "timecapsule",
       "DB_USERNAME": "timecapsule_lambda", "DB_PASSWORD": pw}
env.update(item.split("=", 1) for item in extra)
print(json.dumps({"Variables": env}))
PY
}
