"""One-off helper of LR7: creates the database role used by the Lambda functions of TimeCapsule.

Runs once inside the VPC (the database is reachable only from there), connects as dbadmin and creates the role
timecapsule_lambda that may do only what the functions do: read capsules and users, mark capsules as opened,
read and add notifications. The function is deleted right after the invocation (04-dbsetup.sh).
"""
import os
import ssl

import pg8000.native

GRANTS = [
    "GRANT CONNECT ON DATABASE timecapsule TO timecapsule_lambda",
    "GRANT USAGE ON SCHEMA public TO timecapsule_lambda",
    "GRANT SELECT, UPDATE ON capsules TO timecapsule_lambda",   # opener: UPDATE opened_at; mailer: SELECT
    "GRANT SELECT ON users TO timecapsule_lambda",              # opener: e-mail of the owner
    "GRANT SELECT, INSERT ON notifications TO timecapsule_lambda",
    "GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO timecapsule_lambda",  # id of a new notification
]


def lambda_handler(event, context):
    ctx = ssl.create_default_context()
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE
    con = pg8000.native.Connection(
        user="dbadmin", password=os.environ["ADMIN_PASSWORD"], host=os.environ["DB_HOST"],
        database="timecapsule", ssl_context=ctx, timeout=10,
    )
    password = os.environ["LAMBDA_PASSWORD"]  # hex digits only, safe to put into the statement
    exists = con.run("SELECT 1 FROM pg_roles WHERE rolname = 'timecapsule_lambda'")
    con.run(("ALTER" if exists else "CREATE") + f" ROLE timecapsule_lambda LOGIN PASSWORD '{password}'")
    for sql in GRANTS:
        try:
            con.run(sql)
        except Exception:
            # dbadmin is a member of the owner role timecapsule (ЛР5): grant on its behalf.
            con.run("SET ROLE timecapsule")
            con.run(sql)
            con.run("RESET ROLE")
    rows = con.run(
        "SELECT table_name, string_agg(privilege_type, ',' ORDER BY privilege_type) "
        "FROM information_schema.role_table_grants WHERE grantee = 'timecapsule_lambda' "
        "GROUP BY table_name ORDER BY table_name"
    )
    return {"role": "timecapsule_lambda", "grants": rows}
