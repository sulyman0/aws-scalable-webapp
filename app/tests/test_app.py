import os

os.environ["DISABLE_IMDS"] = "1"
os.environ.pop("DB_HOST", None)

from app import app, zone_class  # noqa: E402


def client():
    app.config["TESTING"] = True
    return app.test_client()


def test_health_is_ok():
    resp = client().get("/health")
    assert resp.status_code == 200
    assert resp.get_json() == {"status": "ok"}


def test_db_health_reports_missing_database():
    assert client().get("/health/db").status_code == 503


def test_index_renders_without_database():
    resp = client().get("/")
    assert resp.status_code == 200
    assert b"No database is configured" in resp.data
    assert b"local" in resp.data


def test_api_info_has_version():
    data = client().get("/api/info").get_json()
    assert set(data) == {"instance_id", "az", "version"}


def test_zone_class():
    assert zone_class("us-east-1a") == "a"
    assert zone_class("us-east-1b") == "b"
    assert zone_class("local") == "x"
