"""GET /profile/hub — the Profile tab in one call."""
from __future__ import annotations

from datetime import datetime, timedelta, timezone

URL = "/api/v1/profile/hub"


def test_hub_for_a_new_user(authed_client):
    r = authed_client.get(URL)
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["account"]["display_name"] == "Test User"
    assert body["account"]["auth_method"] == "email"
    assert body["plan"] == {"is_pro": False, "source": None, "pro_until": None}
    assert 0 < body["percent_complete"] < 100  # shopping style + age from the fixture
    assert body["next_nudge"] == "Add your body shape so cuts flatter you"
    assert body["measurements_added"] == 0
    assert body["settings"]["currency"] == "CAD" and body["settings"]["language"] == "en"
    assert body["referral"] == {"activated": 0, "in_cycle": 0, "goal": 10}
    assert body["style"]["personalize"] is True


def test_completeness_follows_the_answers(authed_client):
    before = authed_client.get(URL).json()["percent_complete"]
    authed_client.patch(
        "/api/v1/profile/style-profile",
        json={"body_shape": "hourglass", "sizes": {"tops": "S"}},
    )
    body = authed_client.get(URL).json()
    assert body["percent_complete"] > before
    assert body["next_nudge"] == "Add your measurements for the best fit"


def test_an_invite_grant_shows_as_pro(authed_client, db):
    user = authed_client.test_user
    user.pro_granted_until = datetime.now(timezone.utc) + timedelta(days=10)
    db.commit()
    plan = authed_client.get(URL).json()["plan"]
    assert plan["is_pro"] is True and plan["source"] == "invite" and plan["pro_until"]


def test_profile_photo_is_stored_square_and_removable(authed_client):
    from io import BytesIO

    from PIL import Image

    buf = BytesIO()
    Image.new("RGB", (800, 600), (120, 80, 60)).save(buf, "PNG")
    r = authed_client.post(
        "/api/v1/profile/photo", files={"file": ("me.png", buf.getvalue(), "image/png")}
    )
    assert r.status_code == 200, r.text
    assert r.json()["avatar_url"]
    r = authed_client.delete("/api/v1/profile/photo")
    assert r.status_code == 200 and r.json()["avatar_url"] is None


def test_profile_photo_rejects_non_images(authed_client):
    r = authed_client.post(
        "/api/v1/profile/photo", files={"file": ("x.png", b"not an image", "image/png")}
    )
    assert r.status_code == 400 and r.json()["detail"]["code"] == "bad_image"


def test_delete_measurements(authed_client):
    r = authed_client.post(
        "/api/v1/profile/measurements",
        json={"height_cm": 175.0, "weight_kg": 70.0, "shoulders_cm": 42.0, "chest_cm": 96.0,
              "waist_cm": 78.0, "inseam_cm": 80.0, "thigh_cm": 56.0, "hips_cm": 98.0,
              "unit_system": "metric"},
    )
    assert r.status_code in (200, 201), r.text
    assert authed_client.get("/api/v1/profile/measurements").status_code == 200
    assert authed_client.delete("/api/v1/profile/measurements").status_code == 204
    assert authed_client.get("/api/v1/profile/measurements").status_code == 404
    assert authed_client.delete("/api/v1/profile/measurements").status_code == 204


def test_the_five_required_measurements_complete_the_measurements_step(authed_client):
    authed_client.patch("/api/v1/profile/style-profile", json={"body_shape": "hourglass"})
    r = authed_client.patch(
        "/api/v1/profile/measurements",
        json={"height_cm": 170.0, "chest_cm": 92.0, "waist_cm": 74.0, "hips_cm": 98.0},
    )
    assert r.status_code == 200, r.text
    body = authed_client.get(URL).json()
    assert body["measurements_added"] == 4
    assert body["measurements_complete"] is False
    assert body["next_nudge"] == "Add your measurements for the best fit"

    authed_client.patch("/api/v1/profile/measurements", json={"shoulders_cm": 41.0})
    body = authed_client.get(URL).json()
    assert body["measurements_complete"] is True
    assert body["next_nudge"] == "Add your sizes to improve fit suggestions"
