"""In-app purchases with the mock store (tokens are
`mock:<user_id>:<product_id>:<days>[:trial]`)."""
from __future__ import annotations

import base64
import json

import pytest

from app.api.dependencies.providers import get_store_billing_provider
from app.core.config import settings
from app.main import app
from app.services.providers.store.mock import MockStoreBillingProvider


@pytest.fixture(autouse=True)
def _mock_store():
    app.dependency_overrides[get_store_billing_provider] = lambda: MockStoreBillingProvider()
    yield
    app.dependency_overrides.pop(get_store_billing_provider, None)


def _token(user, product="zoura_pro_monthly", days=30, trial=False):
    return f"mock:{user.id}:{product}:{days}" + (":trial" if trial else "")


def test_a_verified_purchase_makes_the_user_pro(authed_client, db):
    user = authed_client.test_user
    r = authed_client.post(
        "/api/v1/billing/iap/verify",
        json={"platform": "apple", "product_id": "zoura_pro_monthly", "token": _token(user, trial=True)},
    )
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["is_pro"] and body["status"] == "active" and body["in_trial"]
    db.refresh(user)
    assert user.subscription_tier == "pro"
    hub = authed_client.get("/api/v1/profile/hub").json()["plan"]
    assert hub["is_pro"] and hub["source"] == "app_store"


def test_someone_elses_purchase_is_refused(authed_client, make_user):
    other = make_user(email="other@example.com")
    r = authed_client.post(
        "/api/v1/billing/iap/verify",
        json={"platform": "google", "product_id": "zoura_pro_monthly", "token": _token(other)},
    )
    assert r.status_code == 400 and r.json()["detail"]["code"] == "invalid_purchase"


def test_unknown_product_is_refused(authed_client):
    user = authed_client.test_user
    r = authed_client.post(
        "/api/v1/billing/iap/verify",
        json={"platform": "apple", "product_id": "free_money", "token": _token(user, "free_money")},
    )
    assert r.status_code == 400


def test_an_expiry_notification_drops_pro(authed_client, client, db):
    user = authed_client.test_user
    authed_client.post(
        "/api/v1/billing/iap/verify",
        json={"platform": "apple", "product_id": "zoura_pro_monthly", "token": _token(user)},
    )
    r = client.post("/api/v1/billing/webhook/apple", json={"signedPayload": _token(user, days=-1)})
    assert r.status_code == 204, r.text
    db.refresh(user)
    assert user.subscription_tier == "free"


def test_google_webhook_needs_the_shared_token(client, authed_client, db, monkeypatch):
    user = authed_client.test_user
    monkeypatch.setattr(settings, "google_rtdn_token", "s3cret")
    data = base64.b64encode(
        json.dumps({"subscriptionNotification": {"purchaseToken": _token(user)}}).encode()
    ).decode()
    body = {"message": {"data": data}}
    assert client.post("/api/v1/billing/webhook/google?token=nope", json=body).status_code == 403
    assert client.post("/api/v1/billing/webhook/google?token=s3cret", json=body).status_code == 204
    db.refresh(user)
    assert user.subscription_tier == "pro"  # an unseen subscription tied to its user


def test_restore_skips_what_doesnt_verify(authed_client, db, make_user):
    user = authed_client.test_user
    other = make_user(email="other@example.com")
    r = authed_client.post(
        "/api/v1/billing/iap/restore",
        json={
            "platform": "apple",
            "purchases": [
                {"product_id": "zoura_pro_annual", "token": _token(other, "zoura_pro_annual")},
                {"product_id": "zoura_pro_annual", "token": _token(user, "zoura_pro_annual", 365)},
            ],
        },
    )
    assert r.status_code == 200, r.text
    assert r.json()["is_pro"] and r.json()["product_id"] == "zoura_pro_annual"


def test_plans_show_the_enforced_limits(authed_client):
    body = authed_client.get("/api/v1/billing/plans").json()
    assert body["products"] == ["zoura_pro_monthly", "zoura_pro_annual"]
    limits = {l["key"]: l for l in body["limits"]}
    assert limits["wardrobe_items"] == {"key": "wardrobe_items", "free": 30, "period": "total", "pro": None}
    assert limits["outfits"]["free"] == 21 and limits["outfits"]["period"] == "week"
