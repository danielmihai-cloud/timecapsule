"""Diagnostic helper of LR7: runs one SELECT in the TimeCapsule database and returns the rows.

The database is reachable only from the VPC, so the check "how many notifications are there" is done by this
function. It connects as timecapsule_lambda (the role of the mailer and opener) and refuses anything but SELECT.
The function exists only during the lab and is deleted at the end (08-dbquery.sh delete).
"""
import os
import ssl

import pg8000.native


def lambda_handler(event, context):
    sql = event["sql"].strip().rstrip(";")
    if not sql.lower().startswith("select") or ";" in sql:
        raise ValueError("only a single SELECT is allowed")
    ctx = ssl.create_default_context()
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE
    con = pg8000.native.Connection(
        user=os.environ["DB_USERNAME"], password=os.environ["DB_PASSWORD"], host=os.environ["DB_HOST"],
        database=os.environ["DB_DATABASE"], ssl_context=ctx, timeout=5,
    )
    try:
        rows = con.run(sql)
        return {"columns": [c["name"] for c in con.columns], "rows": [[str(v) for v in r] for r in rows]}
    finally:
        con.close()
