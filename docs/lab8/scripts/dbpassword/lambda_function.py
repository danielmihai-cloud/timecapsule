"""One-off helper of LR8: sets the password of the database role timecapsule that the application uses.

Runs once inside the VPC (the database is reachable only from there), connects as dbadmin and executes
ALTER ROLE. The new password is also stored in Parameter Store (02-secrets.sh), from where ECS passes it to the tasks.
The function is deleted right after the invocation.
"""
import os
import ssl

import pg8000.native


def lambda_handler(event, context):
    ctx = ssl.create_default_context()
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE
    con = pg8000.native.Connection(
        user="dbadmin", password=os.environ["ADMIN_PASSWORD"], host=os.environ["DB_HOST"],
        database="timecapsule", ssl_context=ctx, timeout=10,
    )
    password = os.environ["APP_PASSWORD"]  # hex digits only, safe to put into the statement
    con.run(f"ALTER ROLE timecapsule WITH LOGIN PASSWORD '{password}'")
    return {"role": "timecapsule", "password": "changed"}
