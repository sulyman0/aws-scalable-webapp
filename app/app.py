"""Small Flask app used to demonstrate the AWS infrastructure.

Every page view shows which EC2 instance and Availability Zone answered,
records the request in PostgreSQL (RDS), and loads its static assets from
CloudFront. That makes load balancing, auto scaling and failover visible
in a browser, which is all this app needs to do.
"""
import logging
import os
import socket
import urllib.request
from collections import Counter
from functools import lru_cache

from flask import Flask, jsonify, render_template

try:
    import psycopg2
except ImportError:  # lets the tests run without the database driver
    psycopg2 = None

app = Flask(__name__)
logging.basicConfig(level=logging.INFO)
log = logging.getLogger("webapp")

STATIC_URL = os.environ.get("STATIC_URL", "/static").rstrip("/")
APP_VERSION = os.environ.get("APP_VERSION", "local")
IMDS = "http://169.254.169.254/latest"
RECENT_LIMIT = 40


# ---------------------------------------------------------------- metadata --
def _imds(path):
    """Read EC2 instance metadata using IMDSv2 (session token required)."""
    if os.environ.get("DISABLE_IMDS"):
        return None
    try:
        token_req = urllib.request.Request(
            f"{IMDS}/api/token",
            method="PUT",
            headers={"X-aws-ec2-metadata-token-ttl-seconds": "300"},
        )
        token = urllib.request.urlopen(token_req, timeout=1).read().decode()
        req = urllib.request.Request(
            f"{IMDS}/meta-data/{path}",
            headers={"X-aws-ec2-metadata-token": token},
        )
        return urllib.request.urlopen(req, timeout=1).read().decode()
    except Exception:
        return None


@lru_cache(maxsize=1)
def instance_info():
    return {
        "instance_id": _imds("instance-id") or socket.gethostname(),
        "az": _imds("placement/availability-zone") or "local",
    }


def zone_class(az):
    """Map an AZ name (us-east-1a) to a CSS colour class (a, b, c or x)."""
    letter = az[-1:] if az else ""
    return letter if letter in ("a", "b", "c") else "x"


# ---------------------------------------------------------------- database --
_schema_ready = False


def db_enabled():
    return psycopg2 is not None and bool(os.environ.get("DB_HOST"))


def get_conn():
    return psycopg2.connect(
        host=os.environ["DB_HOST"],
        port=int(os.environ.get("DB_PORT", "5432")),
        dbname=os.environ.get("DB_NAME", "webapp"),
        user=os.environ.get("DB_USER"),
        password=os.environ.get("DB_PASSWORD"),
        connect_timeout=3,
        sslmode="require",  # RDS for PostgreSQL 15+ enforces TLS by default
    )


def ensure_schema(cur):
    global _schema_ready
    if not _schema_ready:
        cur.execute(
            """
            CREATE TABLE IF NOT EXISTS visits (
                id          BIGSERIAL PRIMARY KEY,
                instance_id TEXT NOT NULL,
                az          TEXT NOT NULL,
                visited_at  TIMESTAMPTZ NOT NULL DEFAULT now()
            )
            """
        )
        _schema_ready = True


def record_visit(info):
    """Store this request and return totals plus the most recent requests."""
    if not db_enabled():
        return None
    try:
        conn = get_conn()
        try:
            with conn, conn.cursor() as cur:
                ensure_schema(cur)
                cur.execute(
                    "INSERT INTO visits (instance_id, az) VALUES (%s, %s)",
                    (info["instance_id"], info["az"]),
                )
                cur.execute("SELECT count(*) FROM visits")
                total = cur.fetchone()[0]
                cur.execute(
                    "SELECT instance_id, az, visited_at FROM visits "
                    "ORDER BY id DESC LIMIT %s",
                    (RECENT_LIMIT,),
                )
                rows = cur.fetchall()
        finally:
            conn.close()
    except Exception:
        log.exception("Database request failed")
        return {"error": True}

    recent = [
        {
            "instance_id": r[0],
            "az": r[1],
            "zone": zone_class(r[1]),
            "at": r[2].strftime("%H:%M:%S UTC"),
        }
        for r in rows
    ]
    zones = sorted(Counter(v["az"] for v in recent).items())
    return {"total": total, "recent": recent, "zones": zones}


# ------------------------------------------------------------------ routes --
@app.route("/")
def index():
    info = instance_info()
    stats = record_visit(info)
    return render_template(
        "index.html",
        info=info,
        zone=zone_class(info["az"]),
        stats=stats,
        static_url=STATIC_URL,
        version=APP_VERSION,
        zone_class=zone_class,
    )


@app.route("/health")
def health():
    """Shallow check used by the ALB. It deliberately ignores the database,
    so an RDS failover does not make every instance look unhealthy."""
    return jsonify(status="ok"), 200


@app.route("/health/db")
def health_db():
    if not db_enabled():
        return jsonify(status="not-configured"), 503
    try:
        conn = get_conn()
        try:
            with conn.cursor() as cur:
                cur.execute("SELECT 1")
        finally:
            conn.close()
        return jsonify(status="ok"), 200
    except Exception:
        log.exception("Database health check failed")
        return jsonify(status="unreachable"), 503


@app.route("/api/info")
def api_info():
    return jsonify(**instance_info(), version=APP_VERSION)


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8080, debug=True)
