"""Saved outfits from every day, History's "Add what you wore" for a past
day, and the weekly recap's piece photos."""
from __future__ import annotations

from datetime import datetime, timedelta, timezone

from sqlalchemy import select

from app.core.localtime import user_today
from app.db.models import OutfitHistory, WardrobeWearLog
from tests.factories import make_outfit, make_wardrobe_item


def test_favourites_include_earlier_days_newest_first(authed_client, db):
    user = authed_client.test_user
    top = make_wardrobe_item(db, user, name="Top", category="tops")
    bottom = make_wardrobe_item(db, user, name="Trousers", category="bottoms")
    old = make_outfit(db, user, items=[top, bottom], occasion="casual")
    new = make_outfit(db, user, items=[top, bottom], occasion="work")
    plain = make_outfit(db, user, items=[top, bottom])
    now = datetime.now(timezone.utc)
    old.is_favorite, old.favorited_at = True, now - timedelta(days=9)
    old.created_at = now - timedelta(days=9)
    new.is_favorite, new.favorited_at = True, now
    db.commit()

    r = authed_client.get("/api/v1/outfits/favorites")
    assert r.status_code == 200, r.text
    ids = [o["id"] for o in r.json()["outfits"]]
    assert ids == [str(new.id), str(old.id)]
    assert str(plain.id) not in ids


def test_favourites_are_per_user(client, db, make_user, auth_headers):
    alice = make_user(email="alice@example.com")
    bob = make_user(email="bob@example.com")
    top = make_wardrobe_item(db, alice, name="Top", category="tops")
    bottom = make_wardrobe_item(db, alice, name="Trousers", category="bottoms")
    o = make_outfit(db, alice, items=[top, bottom])
    o.is_favorite = True
    db.commit()
    r = client.get("/api/v1/outfits/favorites", headers=auth_headers(bob))
    assert r.json()["outfits"] == []


def test_log_a_past_day(authed_client, db):
    user = authed_client.test_user
    top = make_wardrobe_item(db, user, name="Top", category="tops")
    bottom = make_wardrobe_item(db, user, name="Trousers", category="bottoms")
    day = user_today(user) - timedelta(days=3)

    r = authed_client.post(
        "/api/v1/outfits/log-past",
        json={"date": day.isoformat(), "item_ids": [str(top.id), str(bottom.id)]},
    )
    assert r.status_code == 201, r.text
    hist = db.scalar(select(OutfitHistory).where(OutfitHistory.user_id == user.id))
    assert hist is not None
    # Shows in History on that day.
    entries = authed_client.get("/api/v1/outfits/history").json()["outfits"]
    assert [e["outfit_id"] for e in entries] == [r.json()["id"]]
    # The pieces were worn that day.
    worn = {
        (w.item_id, w.worn_date)
        for w in db.scalars(select(WardrobeWearLog).where(WardrobeWearLog.user_id == user.id))
    }
    assert worn == {(top.id, day), (bottom.id, day)}


def test_log_past_rules(authed_client, db, make_user):
    user = authed_client.test_user
    top = make_wardrobe_item(db, user, name="Top", category="tops")
    shirt = make_wardrobe_item(db, user, name="Shirt", category="tops")
    bottom = make_wardrobe_item(db, user, name="Trousers", category="bottoms")
    other = make_user(email="other@example.com")
    theirs = make_wardrobe_item(db, other, name="Theirs", category="bottoms")
    today = user_today(user)

    def log(day, ids):
        return authed_client.post(
            "/api/v1/outfits/log-past",
            json={"date": day.isoformat(), "item_ids": [str(i) for i in ids]},
        ).status_code

    assert log(today, [top.id, bottom.id]) == 400  # not a past day
    assert log(today - timedelta(days=400), [top.id, bottom.id]) == 400  # too far
    assert log(today - timedelta(days=1), [top.id, shirt.id]) == 400  # two tops
    assert log(today - timedelta(days=1), [top.id, theirs.id]) == 400  # not theirs
    assert log(today - timedelta(days=1), [top.id]) == 422  # one piece


def test_weekly_recap_top_items_carry_photos(authed_client, db):
    user = authed_client.test_user
    top = make_wardrobe_item(db, user, name="Top", category="tops")
    top.primary_image_url = "https://example.com/top.jpg"
    db.commit()
    r = authed_client.post(f"/api/v1/wardrobe/items/{top.id}/log-worn", json={})
    assert r.status_code == 200, r.text

    report = authed_client.get("/api/v1/wardrobe/analytics/weekly-report").json()
    item = report["top_items"][0]
    assert item["image_url"] == "https://example.com/top.jpg"
    assert item["category"] == "tops"
