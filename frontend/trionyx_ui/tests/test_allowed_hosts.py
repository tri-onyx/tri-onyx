"""Host-header allow-list for the dashboard.

The dashboard has no login: anyone who can reach 127.0.0.1:8080 controls
it, so the loopback-only port binding in docker-compose.yml is the whole
access boundary. That boundary only holds if Django refuses requests whose
``Host`` header names some other site. Otherwise a web page the operator
visits can DNS-rebind its own hostname to 127.0.0.1, become same-origin
with the dashboard, read the CSRF token and drive it — approving queued
BCP/action approvals, editing agent definitions, sending verified prompts.
"""

import pytest
from django.test import Client

from trionyx_ui import gateway

REBOUND_HOST = "attacker.example:8080"


@pytest.fixture(autouse=True)
def _no_gateway(monkeypatch):
    monkeypatch.setattr(gateway, "get_health", lambda: {"status": "ok"})


def test_rejects_foreign_host_header():
    resp = Client().get("/healthz", HTTP_HOST=REBOUND_HOST)
    assert resp.status_code == 400, (
        "dashboard served a request for a foreign Host header; a DNS-rebound "
        "page would be same-origin with the unauthenticated dashboard"
    )


@pytest.mark.parametrize("host", ["localhost:8080", "127.0.0.1:8080", "[::1]:8080"])
def test_accepts_loopback_host_headers(host):
    resp = Client().get("/healthz", HTTP_HOST=host)
    assert resp.status_code == 200


def test_rebound_origin_cannot_approve_pending_items(monkeypatch):
    calls = []
    monkeypatch.setattr(
        gateway, "approve_item", lambda item_id, kind: calls.append((item_id, kind))
    )

    client = Client(enforce_csrf_checks=True)
    token = "a" * 32
    client.cookies["csrftoken"] = token
    resp = client.post(
        "/approvals/item-1",
        {"action": "approve", "kind": "action"},
        HTTP_HOST=REBOUND_HOST,
        HTTP_ORIGIN=f"http://{REBOUND_HOST}",
        HTTP_X_CSRFTOKEN=token,
    )

    assert calls == [], (
        "a same-origin request from a DNS-rebound hostname approved a "
        "pending action — the human approval gate is bypassable from any "
        "web page the operator visits"
    )
    assert resp.status_code == 400
