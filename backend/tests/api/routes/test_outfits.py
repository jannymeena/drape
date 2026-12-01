"""Outfits + Today route tests — ports the bash 05_today.sh and 06_outfits.sh
checks with structured assertions. Exercises the CannedAIProvider's chat()
path end-to-end (the only file that does — wardrobe tests use analyze_image).

Test groups:
  * dashboard / generate
  * reasoning
  * regenerate
  * mix-and-match (deterministic — no AI roundtrip)
  * log + streak + toasts
  * history
"""
from __future__ import annotations

from datetime import date, datetime, timedelta, timezone

from app.core.localtime import user_day_start_utc, user_today
from app.db.models import Outfit
from app.services import outfit_service


def _app_today(user) -> date:
    """The service's notion of 'today': the user's app day (05:00-local
    rollover — Tier 1.2). Streak-walking tests must anchor to the same
    boundary the service uses or they flake around UTC midnight."""
    return user_today(user)

import pytest
from sqlalchemy import select

from app.db.models import Outfit, StreakTracking, WardrobeItem, WardrobeWearLog
from tests.factories import (
    make_catalog,
    make_outfit,
    make_real_wardrobe,
    make_starter_wardrobe,
    make_today_plan,
    make_wardrobe_item,
)


# ---------------------------------------------------------------------------
# /today/dashboard
# ---------------------------------------------------------------------------


def test_dashboard_with_empty_wardrobe_returns_empty_state(authed_client):
    # Nothing to compose an outfit from: the dashboard is a 200 with no
    # outfits and nothing pending (the client renders its "add a few items"
    # empty state). Explicit force-generate still returns a clean 400 below.
    r = authed_client.get("/api/v1/today/dashboard")
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["outfits"] == []
    assert body["wardrobe_ready"] is False
    assert body["needs_styling"] is False
    assert body["wardrobe_mode"] == "wardrobe"
    # The nearest complete look for an empty womenswear wardrobe: a dress
    # (shoes are optional, never missing).
    assert body["missing_roles"] == ["dress"]


def test_force_generate_with_empty_wardrobe_returns_400(authed_client):
    r = authed_client.post("/api/v1/today/generate-outfits", json={})
    assert r.status_code == 400, r.text
    assert "wardrobe" in r.text.lower() or "item" in r.text.lower() or "pieces" in r.text.lower()


def test_toggle_favorite_flips_and_surfaces_on_dashboard(authed_client, db):
    outfit = make_outfit(db, authed_client.test_user, occasion="work")
    r = authed_client.post(f"/api/v1/outfits/{outfit.id}/toggle-favorite")
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["is_favorite"] is True and body["favorited_at"] is not None
    # Flips back off.
    r2 = authed_client.post(f"/api/v1/outfits/{outfit.id}/toggle-favorite")
    assert r2.json()["is_favorite"] is False and r2.json()["favorited_at"] is None


def test_toggle_favorite_unknown_outfit_returns_404(authed_client):
    import uuid

    r = authed_client.post(f"/api/v1/outfits/{uuid.uuid4()}/toggle-favorite")
    assert r.status_code == 404


def test_dashboard_with_single_item_wardrobe_does_not_500(authed_client, db):
    # Regression: a 1-item wardrobe can't satisfy the proposal's >=2 min_length.
    make_today_plan(db, authed_client.test_user)
    make_real_wardrobe(db, authed_client.test_user, count=1)
    r = authed_client.get("/api/v1/today/dashboard")
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["outfits"] == []
    assert body["wardrobe_ready"] is False
    assert body["needs_styling"] is False


def test_dashboard_without_a_plan_asks_for_one(authed_client, db):
    make_real_wardrobe(db, authed_client.test_user, count=9)
    body = authed_client.get("/api/v1/today/dashboard").json()
    assert body["needs_plan"] is True
    assert body["wardrobe_ready"] is True
    assert body["outfits"] == [] and body["needs_styling"] is False


def test_dashboard_read_only_returns_pending_not_generated(authed_client, db):
    # The dashboard is read-only: a planned day with a ready wardrobe and no
    # outfits yet returns an empty `outfits` list and `needs_styling`; the
    # client asks for the looks via POST /today/outfits.
    make_today_plan(db, authed_client.test_user)
    make_real_wardrobe(db, authed_client.test_user, count=9)
    r = authed_client.get("/api/v1/today/dashboard")
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["outfits"] == []
    assert body["wardrobe_ready"] is True
    assert body["needs_plan"] is False
    assert body["needs_styling"] is True
    assert body["usage"]["outfit_target_per_day"] == 3
    assert body["banners"]["starter_wardrobe"] is False
    # No measurements submitted -> the resume banner flag is on.
    assert body["banners"]["incomplete_profile"] is True
    # No AI ran: the read path must not have created any outfit rows.
    assert (
        db.query(Outfit).filter_by(user_id=authed_client.test_user.id).count() == 0
    )


def test_dashboard_in_starter_mode_styles_one_look(authed_client, db):
    user = authed_client.test_user
    make_catalog(db)
    from app.services import starter_wardrobe_service

    starter_wardrobe_service.assign(db, user=user)
    make_today_plan(db, user)
    body = authed_client.get("/api/v1/today/dashboard").json()
    assert body["wardrobe_mode"] == "starter"
    assert body["needs_styling"] is True
    assert body["usage"]["outfit_target_per_day"] == 1


def test_dashboard_returns_existing_today_outfits(authed_client, db):
    """The read-only dashboard surfaces the plan's looks already styled
    today, and asks for nothing more."""
    user = authed_client.test_user
    make_today_plan(db, user)
    items = make_real_wardrobe(db, user, count=9)
    for slot in (0, 1):
        make_outfit(
            db, user, occasion="work", items=items[:3], slot=slot,
            day_occasion="work_day", dress_level="business",
        )
    # Another plan's look (the plan changed since) doesn't show.
    make_outfit(db, user, occasion="casual", items=items[:3], slot=2,
                day_occasion="day_off", dress_level="casual")
    first = authed_client.get("/api/v1/today/dashboard").json()
    second = authed_client.get("/api/v1/today/dashboard").json()
    assert [o["id"] for o in first["outfits"]] == [o["id"] for o in second["outfits"]]
    assert [o["slot"] for o in first["outfits"]] == [0, 1]
    assert first["needs_styling"] is False


def test_generated_outfit_image_url_is_null(authed_client, db):
    """Decision #2: server doesn't render flat-lay composites."""
    make_today_plan(db, authed_client.test_user)
    make_real_wardrobe(db, authed_client.test_user, count=9)
    r = authed_client.post("/api/v1/today/outfits", json={})
    assert r.status_code == 200, r.text
    assert [o["image_url"] for o in r.json()["outfits"]] == [None]


# ---------------------------------------------------------------------------
# /today/generate-outfits
# ---------------------------------------------------------------------------


def test_generate_force_creates_outfits_with_requested_occasion(authed_client, db):
    make_real_wardrobe(db, authed_client.test_user, count=9)
    r = authed_client.post("/api/v1/today/generate-outfits", json={"occasions": ["gym"]})
    assert r.status_code == 200, r.text
    body = r.json()
    assert len(body["outfits"]) == 1
    assert body["outfits"][0]["occasion"] == "gym"
    assert body["outfits"][0]["slot"] is None  # off-dashboard


def test_generate_with_no_wardrobe_returns_400(authed_client):
    r = authed_client.post("/api/v1/today/generate-outfits", json={"occasions": ["work"]})
    assert r.status_code == 400


# ---------------------------------------------------------------------------
# /today/outfits  (the day's looks in one call — free + idempotent)
# ---------------------------------------------------------------------------


def test_style_today_creates_looks_from_own_items(authed_client, db):
    # The canned AI's reply doesn't parse, so this is the rule-shaped
    # fallback look — still only the user's own pieces.
    user = authed_client.test_user
    make_today_plan(db, user)
    make_catalog(db)  # shop products exist but never join
    make_real_wardrobe(db, user, count=9)
    r = authed_client.post("/api/v1/today/outfits", json={})
    assert r.status_code == 200, r.text
    [look] = r.json()["outfits"]
    assert r.json()["missing_roles"] == []
    assert look["occasion"] == "work"
    assert (look["day_occasion"], look["dress_level"], look["slot"]) == ("work_day", "business", 0)
    assert look["shop_the_look"] is False
    assert 2 <= len(look["items"]) <= 6
    user_item_ids = {
        str(i.id) for i in db.query(WardrobeItem).filter_by(user_id=user.id).all()
    }
    for it in look["items"]:
        assert it["item_id"] in user_item_ids


def test_style_today_does_not_consume_usage(authed_client, db):
    # The daily set is free — it must NOT count against the weekly outfit
    # limit. Only manual regenerate does.
    make_today_plan(db, authed_client.test_user)
    make_real_wardrobe(db, authed_client.test_user, count=9)
    before = authed_client.get("/api/v1/usage/current-week").json()["outfits"]["used"]
    assert authed_client.post("/api/v1/today/outfits").status_code == 200
    after = authed_client.get("/api/v1/usage/current-week").json()["outfits"]["used"]
    assert before == 0
    assert after == 0


def test_style_today_is_idempotent(authed_client, db):
    # A double-fire returns the same looks and creates no more rows
    # (guards a rapid client refresh).
    make_today_plan(db, authed_client.test_user)
    make_real_wardrobe(db, authed_client.test_user, count=9)
    first = authed_client.post("/api/v1/today/outfits", json={})
    second = authed_client.post("/api/v1/today/outfits", json={})
    assert first.status_code == 200 and second.status_code == 200
    ids = [o["id"] for o in first.json()["outfits"]]
    assert ids and [o["id"] for o in second.json()["outfits"]] == ids
    assert db.query(Outfit).filter_by(user_id=authed_client.test_user.id).count() == len(ids)
    body = authed_client.get("/api/v1/today/dashboard").json()
    assert [o["id"] for o in body["outfits"]] == ids and body["needs_styling"] is False


def test_style_today_without_a_plan_returns_400(authed_client, db):
    make_real_wardrobe(db, authed_client.test_user, count=9)
    r = authed_client.post("/api/v1/today/outfits", json={})
    assert r.status_code == 400, r.text
    assert "plan" in r.text.lower()


# ---------------------------------------------------------------------------
# /outfits/{id}/reasoning
# ---------------------------------------------------------------------------


def test_reasoning_returns_full_text_and_items(authed_client, db):
    items = make_starter_wardrobe(db, authed_client.test_user, count=6)
    outfit = make_outfit(db, authed_client.test_user, items=items[:4])
    r = authed_client.get(f"/api/v1/outfits/{outfit.id}/reasoning")
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["outfit_id"] == str(outfit.id)
    assert body["full_text"]
    assert len(body["items"]) == 4
    assert body["compatibility_score"] is not None
    assert body["compatibility_label"] in (
        "High compatibility", "Solid compatibility", "Could be better"
    )


def test_reasoning_cross_user_returns_404(client, make_user, auth_headers, db):
    alice = make_user(email="alice@example.com")
    bob = make_user(email="bob@example.com")
    items = make_starter_wardrobe(db, alice, count=4)
    outfit = make_outfit(db, alice, items=items)
    r = client.get(
        f"/api/v1/outfits/{outfit.id}/reasoning", headers=auth_headers(bob)
    )
    assert r.status_code == 404


# ---------------------------------------------------------------------------
# /outfits/{id}/regenerate
# ---------------------------------------------------------------------------


def test_regenerate_returns_new_outfit_with_disjoint_items(authed_client, db):
    items = make_real_wardrobe(db, authed_client.test_user, count=9)
    prior = make_outfit(db, authed_client.test_user, items=items[:4])
    prior_ids = {it["item_id"] for it in prior.items}

    r = authed_client.post(f"/api/v1/outfits/{prior.id}/regenerate")
    assert r.status_code == 200, r.text
    fresh = r.json()
    fresh_ids = {it["item_id"] for it in fresh["items"]}
    assert fresh["id"] != str(prior.id)
    # CannedAIProvider picks the first 4 ids in the prompt; regenerate excludes
    # prior items, so the new set must be disjoint when wardrobe ≥ 8 items.
    assert fresh_ids.isdisjoint(prior_ids), \
        f"regenerate didn't exclude prior items: {fresh_ids & prior_ids}"


def test_regenerate_unknown_outfit_returns_404(authed_client):
    fake_id = "00000000-0000-0000-0000-000000000000"
    r = authed_client.post(f"/api/v1/outfits/{fake_id}/regenerate")
    assert r.status_code == 404


def test_regenerate_cross_user_returns_404(client, make_user, auth_headers, db):
    alice = make_user(email="alice@example.com")
    bob = make_user(email="bob@example.com")
    items = make_starter_wardrobe(db, alice, count=4)
    outfit = make_outfit(db, alice, items=items)
    r = client.post(
        f"/api/v1/outfits/{outfit.id}/regenerate", headers=auth_headers(bob)
    )
    assert r.status_code == 404


# ---------------------------------------------------------------------------
# /outfits/{id}/mix-and-match  (deterministic; no AI roundtrip)
# ---------------------------------------------------------------------------


def test_mix_and_match_swaps_item_and_recomputes_score(authed_client, db):
    items = make_starter_wardrobe(db, authed_client.test_user, count=6)
    outfit = make_outfit(db, authed_client.test_user, items=items[:4])
    old_id, new_id = items[0].id, items[4].id

    r = authed_client.post(
        f"/api/v1/outfits/{outfit.id}/mix-and-match",
        json={"swapped_items": [{"old_item_id": str(old_id), "new_item_id": str(new_id)}]},
    )
    assert r.status_code == 200, r.text
    body = r.json()
    new_ids = {it["item_id"] for it in body["items"]}
    assert str(old_id) not in new_ids
    assert str(new_id) in new_ids
    assert body["compatibility_score"] is not None


def test_mix_and_match_round_trip_restores_items(authed_client, db):
    """A→B then B→A should restore the original *item set* on the outfit row.

    We don't assert on the literal compatibility_score, because the score
    seeded by the factory (80) is a placeholder, while mix-and-match always
    recomputes via `_compatibility_score(items)` — a deterministic function
    of the item set. So the meaningful invariant is: items round-trip back.
    """
    items = make_starter_wardrobe(db, authed_client.test_user, count=6)
    outfit = make_outfit(db, authed_client.test_user, items=items[:4])
    original_item_ids = sorted(str(i.id) for i in items[:4])
    old_id, new_id = items[0].id, items[4].id

    authed_client.post(
        f"/api/v1/outfits/{outfit.id}/mix-and-match",
        json={"swapped_items": [{"old_item_id": str(old_id), "new_item_id": str(new_id)}]},
    )
    r_back = authed_client.post(
        f"/api/v1/outfits/{outfit.id}/mix-and-match",
        json={"swapped_items": [{"old_item_id": str(new_id), "new_item_id": str(old_id)}]},
    )
    assert r_back.status_code == 200
    final_item_ids = sorted(it["item_id"] for it in r_back.json()["items"])
    assert final_item_ids == original_item_ids


def test_mix_and_match_scorer_is_deterministic(authed_client, db):
    """Same swap, run twice → same score. Proves the scorer is pure (no
    hidden state) without coupling the test to specific score values."""
    items = make_starter_wardrobe(db, authed_client.test_user, count=6)
    outfit = make_outfit(db, authed_client.test_user, items=items[:4])
    old_id, new_id = items[0].id, items[4].id
    payload = {"swapped_items": [{"old_item_id": str(old_id), "new_item_id": str(new_id)}]}

    r1 = authed_client.post(f"/api/v1/outfits/{outfit.id}/mix-and-match", json=payload)
    # Swap back so the next A→B starts from the same item set.
    authed_client.post(
        f"/api/v1/outfits/{outfit.id}/mix-and-match",
        json={"swapped_items": [{"old_item_id": str(new_id), "new_item_id": str(old_id)}]},
    )
    r2 = authed_client.post(f"/api/v1/outfits/{outfit.id}/mix-and-match", json=payload)
    assert r1.json()["compatibility_score"] == r2.json()["compatibility_score"]


def test_mix_and_match_with_unknown_new_item_returns_400(authed_client, db):
    items = make_starter_wardrobe(db, authed_client.test_user, count=4)
    outfit = make_outfit(db, authed_client.test_user, items=items)
    fake = "00000000-0000-0000-0000-000000000000"
    r = authed_client.post(
        f"/api/v1/outfits/{outfit.id}/mix-and-match",
        json={"swapped_items": [{"old_item_id": str(items[0].id), "new_item_id": fake}]},
    )
    assert r.status_code == 400


def test_mix_and_match_with_other_users_item_returns_400(client, make_user, auth_headers, db):
    """Service must validate the new item belongs to the calling user, not
    just exist somewhere in the DB. Otherwise Bob could swap Alice's blouse in."""
    alice = make_user(email="alice@example.com")
    bob = make_user(email="bob@example.com")
    bob_items = make_starter_wardrobe(db, bob, count=4)
    bob_outfit = make_outfit(db, bob, items=bob_items)
    alice_items = make_starter_wardrobe(db, alice, count=2)

    r = client.post(
        f"/api/v1/outfits/{bob_outfit.id}/mix-and-match",
        headers=auth_headers(bob),
        json={
            "swapped_items": [
                {"old_item_id": str(bob_items[0].id), "new_item_id": str(alice_items[0].id)}
            ]
        },
    )
    assert r.status_code == 400


# ---------------------------------------------------------------------------
# /outfits/{id}/log + streak + toast variants
# ---------------------------------------------------------------------------


def test_log_first_outfit_returns_default_toast_and_streak_1(authed_client, db):
    items = make_starter_wardrobe(db, authed_client.test_user, count=4)
    outfit = make_outfit(db, authed_client.test_user, items=items)

    r = authed_client.post(f"/api/v1/outfits/{outfit.id}/log")
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["toast"]["type"] == "default"
    assert body["current_streak"] == 1
    assert body["total_outfits_logged"] == 1


def test_log_advances_streak_to_streak_toast(authed_client, db):
    """Streak toast fires when current_streak ≥ 3 AND total isn't a milestone.
    We rewrite last_logged_date to yesterday so the next log produces streak=3."""
    items = make_starter_wardrobe(db, authed_client.test_user, count=4)
    o1 = make_outfit(db, authed_client.test_user, items=items, occasion="work")
    o2 = make_outfit(db, authed_client.test_user, items=items, occasion="casual")

    # First log → streak=1, total=1.
    authed_client.post(f"/api/v1/outfits/{o1.id}/log")

    # Walk the streak: pretend yesterday's already counted.
    streak = db.scalar(
        select(StreakTracking).where(
            StreakTracking.user_id == authed_client.test_user.id
        )
    )
    streak.last_logged_date = _app_today(authed_client.test_user) - timedelta(days=1)
    streak.current_streak = 2
    db.commit()

    r = authed_client.post(f"/api/v1/outfits/{o2.id}/log")
    assert r.status_code == 200
    body = r.json()
    assert body["toast"]["type"] == "streak"
    assert body["current_streak"] == 3


def test_log_advances_to_milestone_toast(authed_client, db):
    """5 is a milestone (CTO doc). Pre-set total=4, then logging the 5th outfit
    fires milestone (which wins over streak by priority)."""
    items = make_starter_wardrobe(db, authed_client.test_user, count=4)
    outfit = make_outfit(db, authed_client.test_user, items=items)

    # Seed a streak row at total=4. Set last_logged_date so the next log is
    # *not* a same-day no-op.
    streak = StreakTracking(
        user_id=authed_client.test_user.id,
        current_streak=0,
        longest_streak=0,
        total_outfits_logged=4,
        last_logged_date=_app_today(authed_client.test_user) - timedelta(days=2),
    )
    db.add(streak)
    db.commit()

    r = authed_client.post(f"/api/v1/outfits/{outfit.id}/log")
    assert r.status_code == 200
    body = r.json()
    assert body["toast"]["type"] == "milestone"
    assert body["total_outfits_logged"] == 5


def test_log_idempotent_same_day(authed_client, db):
    """Logging the same outfit twice on the same day shouldn't double-count
    streak or total."""
    items = make_starter_wardrobe(db, authed_client.test_user, count=4)
    outfit = make_outfit(db, authed_client.test_user, items=items)

    r1 = authed_client.post(f"/api/v1/outfits/{outfit.id}/log").json()
    r2 = authed_client.post(f"/api/v1/outfits/{outfit.id}/log").json()
    assert r1["current_streak"] == r2["current_streak"]
    assert r1["total_outfits_logged"] == r2["total_outfits_logged"]


def test_log_records_a_wear_for_each_real_item(authed_client, db):
    """Logging an outfit wears its pieces: one wear-log row per real item for
    the user's app day (so Profile intelligence sees it); starter pieces are
    skipped, and a same-day re-log doesn't double-count."""
    user = authed_client.test_user
    shirt = make_wardrobe_item(db, user, name="Shirt", purchase_price=60.0)
    jeans = make_wardrobe_item(db, user, name="Jeans", category="bottoms")
    starter = make_wardrobe_item(
        db, user, name="Starter Shoes", category="shoes", is_starter_wardrobe=True
    )
    outfit = make_outfit(db, user, items=[shirt, jeans, starter])

    assert authed_client.post(f"/api/v1/outfits/{outfit.id}/log").status_code == 200
    assert authed_client.post(f"/api/v1/outfits/{outfit.id}/log").status_code == 200

    logs = db.scalars(
        select(WardrobeWearLog).where(WardrobeWearLog.user_id == user.id)
    ).all()
    assert {l.item_id for l in logs} == {shirt.id, jeans.id}
    assert {l.worn_date for l in logs} == {_app_today(user)}
    for item in (shirt, jeans, starter):
        db.refresh(item)
    assert (shirt.worn_count, jeans.worn_count, starter.worn_count) == (1, 1, 0)
    assert shirt.last_worn == _app_today(user)
    assert float(shirt.cost_per_wear) == 60.0


def test_log_wear_skips_items_already_marked_worn_today(authed_client, db):
    """An item marked worn from its detail screen earlier the same day keeps
    worn_count=1 when the outfit containing it is logged."""
    user = authed_client.test_user
    shirt = make_wardrobe_item(db, user, name="Shirt")
    r = authed_client.post(
        f"/api/v1/wardrobe/items/{shirt.id}/log-worn",
        json={"worn_date": _app_today(user).isoformat()},
    )
    assert r.status_code == 200, r.text
    outfit = make_outfit(db, user, items=[shirt])

    assert authed_client.post(f"/api/v1/outfits/{outfit.id}/log").status_code == 200
    db.refresh(shirt)
    assert shirt.worn_count == 1


def test_log_unknown_outfit_returns_404(authed_client):
    fake_id = "00000000-0000-0000-0000-000000000000"
    r = authed_client.post(f"/api/v1/outfits/{fake_id}/log")
    assert r.status_code == 404


# ---------------------------------------------------------------------------
# /outfits/history
# ---------------------------------------------------------------------------


def test_history_empty_returns_zero(authed_client):
    r = authed_client.get("/api/v1/outfits/history?filter=all")
    assert r.status_code == 200
    body = r.json()
    assert body["total_count"] == 0
    assert body["filter"] == "all"


def test_history_after_log_includes_outfit(authed_client, db):
    items = make_starter_wardrobe(db, authed_client.test_user, count=4)
    outfit = make_outfit(db, authed_client.test_user, items=items)
    authed_client.post(f"/api/v1/outfits/{outfit.id}/log")

    r = authed_client.get("/api/v1/outfits/history?filter=all")
    assert r.status_code == 200
    body = r.json()
    assert body["total_count"] == 1
    assert body["outfits"][0]["outfit_id"] == str(outfit.id)


def test_history_this_week_filter(authed_client, db):
    items = make_starter_wardrobe(db, authed_client.test_user, count=4)
    outfit = make_outfit(db, authed_client.test_user, items=items)
    authed_client.post(f"/api/v1/outfits/{outfit.id}/log")

    r_all = authed_client.get("/api/v1/outfits/history?filter=all")
    r_week = authed_client.get("/api/v1/outfits/history?filter=this_week")
    # Today's log falls inside this_week → both counts equal.
    assert r_all.json()["total_count"] == r_week.json()["total_count"] == 1
    assert r_week.json()["filter"] == "this_week"


def test_history_bad_filter_returns_422(authed_client):
    r = authed_client.get("/api/v1/outfits/history?filter=last_year")
    assert r.status_code == 422


def test_dashboard_incomplete_profile_clears_after_measurements(authed_client, db):
    """The banner flag keys off measurement completeness (is_complete), not
    onboarding_completed: a user who finished onboarding but skipped
    measurements must still get the flag; submitting clears it."""
    make_starter_wardrobe(db, authed_client.test_user, count=9)
    authed_client.test_user.onboarding_completed = True
    db.commit()

    r = authed_client.get("/api/v1/today/dashboard")
    assert r.json()["banners"]["incomplete_profile"] is True

    meas = {
        "height_cm": 175.0,
        "weight_kg": 70.0,
        "shoulders_cm": 42.0,
        "chest_cm": 96.0,
        "waist_cm": 78.0,
        "inseam_cm": 80.0,
        "thigh_cm": 56.0,
        "hips_cm": 98.0,
        "unit_system": "metric",
    }
    r = authed_client.post("/api/v1/profile/measurements", json=meas)
    assert r.status_code == 200, r.text

    r = authed_client.get("/api/v1/today/dashboard")
    assert r.json()["banners"]["incomplete_profile"] is False


# ---------------------------------------------------------------------------
# Starter-wardrobe banner + dismissal (1.4)
# ---------------------------------------------------------------------------


def _assign_starter(client, db):
    make_catalog(db)
    r = client.post("/api/v1/starter-wardrobe/assign", json={})
    assert r.status_code == 200, r.text


def _starter_banner(client) -> bool:
    r = client.get("/api/v1/today/dashboard")
    assert r.status_code == 200, r.text
    return r.json()["banners"]["starter_wardrobe"]


def test_starter_banner_shows_for_active_assignment(authed_client, db):
    _assign_starter(authed_client, db)
    assert _starter_banner(authed_client) is True


def test_starter_banner_hides_after_dismiss(authed_client, db):
    _assign_starter(authed_client, db)
    r = authed_client.post("/api/v1/today/banners/starter_wardrobe/dismiss")
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["banner"] == "starter_wardrobe"
    assert body["hidden_for_days"] == 7
    assert _starter_banner(authed_client) is False


def test_starter_banner_hides_with_five_real_items(authed_client, db):
    _assign_starter(authed_client, db)
    for i in range(5):
        make_wardrobe_item(db, authed_client.test_user, name=f"Real {i}")
    assert _starter_banner(authed_client) is False


def test_starter_banner_false_without_assignment(authed_client, db):
    make_starter_wardrobe(db, authed_client.test_user, count=4)  # items, no row
    assert _starter_banner(authed_client) is False


def test_dismiss_unknown_banner_422(authed_client):
    r = authed_client.post("/api/v1/today/banners/nonsense/dismiss")
    assert r.status_code == 422


def test_regenerating_supersedes_its_own_card_not_another_slot(authed_client, db):
    """Regression: `regenerate` appends a row rather than replacing the prior
    one. The dashboard shows the newest generation per slot, so a regenerate
    replaces its own card and never pushes another look off the dashboard."""
    user = authed_client.test_user
    make_today_plan(db, user)
    # Inside today's app day even just after its 5 am rollover.
    now = max(
        datetime.now(timezone.utc), user_day_start_utc(user) + timedelta(minutes=31)
    )

    def look(slot, created_at):
        db.add(
            Outfit(
                user_id=user.id,
                occasion="work",
                day_occasion="work_day",
                dress_level="business",
                slot=slot,
                items=[],
                generation_method="ai",
                created_at=created_at,
            )
        )

    # Three looks generated this morning...
    for slot in range(3):
        look(slot, now - timedelta(minutes=30 - slot))
    # ...then look 2 (slot 1) regenerated, which appends rather than replaces.
    look(1, now)
    db.commit()

    shown = outfit_service.todays_outfits(db, user=user)

    assert [o.slot for o in shown] == [0, 1, 2], "every slot keeps its card"
    assert shown[1].created_at == max(o.created_at for o in shown)


# ---------------------------------------------------------------------------
# /today/dashboard weather
# ---------------------------------------------------------------------------


def test_dashboard_weather_is_current_not_the_outfits_snapshot(authed_client, db):
    """The chip shows live conditions (stub: 14°C) even when today's outfits
    were styled for different weather — that snapshot stays on the outfit."""
    make_today_plan(db, authed_client.test_user)
    items = make_real_wardrobe(db, authed_client.test_user, count=9)
    outfit = make_outfit(
        db, authed_client.test_user, occasion="work", items=items[:4],
        slot=0, day_occasion="work_day", dress_level="business",
    )
    outfit.weather_context = {"temp_c": 30.0, "feels_like_c": 32.0, "condition": "clear"}
    db.commit()

    body = authed_client.get("/api/v1/today/dashboard?lat=43.65&lon=-79.38").json()
    assert body["weather"]["temp_c"] == 14.0
    assert body["outfits"][0]["weather_context"]["temp_c"] == 30.0
    assert body["weather_attribution"] is None  # the stub needs no attribution


def test_dashboard_carries_provider_attribution(authed_client):
    from app.api.dependencies.providers import get_weather_provider
    from app.services.providers.weather.base import WeatherAttribution
    from scripts.verify_phase_6c import _StubWeatherProvider

    class _Attributed(_StubWeatherProvider):
        @property
        def attribution(self) -> WeatherAttribution:
            return WeatherAttribution(
                service_name="Apple Weather",
                logo_light_url="https://example.test/light.png",
                logo_dark_url="https://example.test/dark.png",
                legal_url="https://example.test/legal",
            )

    authed_client.app.dependency_overrides[get_weather_provider] = _Attributed
    body = authed_client.get("/api/v1/today/dashboard").json()
    assert body["weather_attribution"] == {
        "service_name": "Apple Weather",
        "logo_light_url": "https://example.test/light.png",
        "logo_dark_url": "https://example.test/dark.png",
        "legal_url": "https://example.test/legal",
    }


def test_dashboard_without_weather_omits_attribution(authed_client):
    from app.api.dependencies.providers import get_weather_provider
    from app.services.providers.weather.base import WeatherProviderError
    from scripts.verify_phase_6c import _StubWeatherProvider

    class _Down(_StubWeatherProvider):
        async def current(self, lat, lon):
            raise WeatherProviderError("weather_auth_failed", "rejected")

    authed_client.app.dependency_overrides[get_weather_provider] = _Down
    body = authed_client.get("/api/v1/today/dashboard").json()
    assert body["weather"] is None
    assert body["weather_attribution"] is None
