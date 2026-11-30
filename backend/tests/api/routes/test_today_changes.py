"""Today's 'coming soon' gaps, built: Copy last week, Mix & match adding and
removing pieces, Change it's "Update this outfit" (keep pieces, reasons,
"Not for me") and the reasoning factors worked out from the outfit."""
from __future__ import annotations

from datetime import timedelta

from sqlalchemy import select

from app.core.localtime import user_today
from app.db.models import DayPlan, UserSettings
from tests.factories import make_outfit, make_real_wardrobe, make_wardrobe_item


# --- Copy last week ---------------------------------------------------------


def test_copy_last_week_fills_open_days_and_keeps_planned_ones(authed_client, db):
    user = authed_client.test_user
    today = user_today(user)
    # Last week: two plans (rows written directly — past days are read-only
    # through the API).
    for back, occasion in ((7, "work_day"), (6, "day_off")):
        db.add(
            DayPlan(
                user_id=user.id,
                plan_date=today - timedelta(days=back),
                occasion=occasion,
                dress_level="smart_casual",
                note=f"note {back}",
                skipped=False,
            )
        )
    db.commit()
    # Tomorrow is already planned: it stays as it is.
    r = authed_client.put(
        f"/api/v1/today/plans/{(today + timedelta(days=1)).isoformat()}",
        json={"occasion": "travel", "dress_level": "casual"},
    )
    assert r.status_code == 200, r.text

    r = authed_client.post("/api/v1/today/plans/copy-last-week")
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["copied"] == 1  # today ← last week's same day; tomorrow kept
    days = {d["date"]: d["plan"] for d in body["days"]}
    assert days[today.isoformat()] == {
        "occasion": "work_day",
        "dress_level": "smart_casual",
        "note": "note 7",
    }
    assert days[(today + timedelta(days=1)).isoformat()]["occasion"] == "travel"
    assert days[(today + timedelta(days=2)).isoformat()] is None


def test_copy_last_week_with_nothing_to_copy(authed_client):
    r = authed_client.post("/api/v1/today/plans/copy-last-week")
    assert r.status_code == 200
    assert r.json()["copied"] == 0
    assert len(r.json()["days"]) == 7


# --- Mix & match: add and remove -------------------------------------------


def _mix(client, outfit, swaps):
    return client.post(
        f"/api/v1/outfits/{outfit.id}/mix-and-match", json={"swapped_items": swaps}
    )


def test_mix_adds_a_piece_to_an_empty_slot(authed_client, db):
    user = authed_client.test_user
    top = make_wardrobe_item(db, user, name="Top", category="tops")
    bottom = make_wardrobe_item(db, user, name="Trousers", category="bottoms")
    shoes = make_wardrobe_item(db, user, name="Loafers", category="shoes")
    outfit = make_outfit(db, user, items=[top, bottom])

    r = _mix(authed_client, outfit, [{"new_item_id": str(shoes.id)}])
    assert r.status_code == 200, r.text
    assert [i["name"] for i in r.json()["items"]] == ["Top", "Trousers", "Loafers"]


def test_mix_removes_a_piece(authed_client, db):
    user = authed_client.test_user
    top = make_wardrobe_item(db, user, name="Top", category="tops")
    bottom = make_wardrobe_item(db, user, name="Trousers", category="bottoms")
    coat = make_wardrobe_item(db, user, name="Coat", category="outerwear")
    outfit = make_outfit(db, user, items=[top, bottom, coat])

    r = _mix(authed_client, outfit, [{"old_item_id": str(coat.id)}])
    assert r.status_code == 200, r.text
    assert [i["name"] for i in r.json()["items"]] == ["Top", "Trousers"]


def test_mix_keeps_a_real_look(authed_client, db):
    user = authed_client.test_user
    top = make_wardrobe_item(db, user, name="Top", category="tops")
    bottom = make_wardrobe_item(db, user, name="Trousers", category="bottoms")
    other_top = make_wardrobe_item(db, user, name="Shirt", category="tops")
    outfit = make_outfit(db, user, items=[top, bottom])

    # Too few pieces left.
    assert _mix(authed_client, outfit, [{"old_item_id": str(bottom.id)}]).status_code == 400
    # Two tops.
    assert _mix(authed_client, outfit, [{"new_item_id": str(other_top.id)}]).status_code == 400
    # Neither id.
    assert _mix(authed_client, outfit, [{}]).status_code == 422


# --- Change it: Update this outfit -----------------------------------------


def test_update_keeps_pieces_and_tells_the_stylist_why(authed_client, db, canned_ai):
    user = authed_client.test_user
    items = make_real_wardrobe(db, user, count=9)
    prior = make_outfit(db, user, items=items[:4])
    keep = items[1]

    r = authed_client.post(
        f"/api/v1/outfits/{prior.id}/regenerate",
        json={
            "reasons": ["too_formal", "other"],
            "note": "something for a gallery opening",
            "keep_item_ids": [str(keep.id)],
        },
    )
    assert r.status_code == 200, r.text
    fresh_ids = [i["item_id"] for i in r.json()["items"]]
    assert str(keep.id) in fresh_ids
    # The other prior pieces are left out.
    assert not {str(i.id) for i in items[:4] if i.id != keep.id} & set(fresh_ids)
    told = canned_ai.prompts[-1]
    assert "it felt too formal" in told
    assert "something for a gallery opening" in told
    assert f"Keep these pieces in the new look: {keep.name}" in told


def test_update_can_only_keep_the_outfits_own_pieces(authed_client, db):
    user = authed_client.test_user
    items = make_real_wardrobe(db, user, count=9)
    prior = make_outfit(db, user, items=items[:4])
    r = authed_client.post(
        f"/api/v1/outfits/{prior.id}/regenerate",
        json={"keep_item_ids": [str(items[6].id)]},
    )
    assert r.status_code == 400


def test_not_for_me_is_remembered(authed_client, db):
    user = authed_client.test_user
    items = make_real_wardrobe(db, user, count=9)
    prior = make_outfit(db, user, items=items[:4])
    r = authed_client.post(
        f"/api/v1/outfits/{prior.id}/regenerate", json={"not_for_me": True}
    )
    assert r.status_code == 200, r.text
    prefs = db.scalar(
        select(UserSettings.style_preferences).where(UserSettings.user_id == user.id)
    )
    assert len(prefs["disliked_looks"]) == 1
    from app.services import outfit_service

    assert outfit_service.disliked_looks(db, user=user)


def test_plain_regenerate_still_works_without_a_body(authed_client, db):
    user = authed_client.test_user
    items = make_real_wardrobe(db, user, count=9)
    prior = make_outfit(db, user, items=items[:4])
    assert authed_client.post(f"/api/v1/outfits/{prior.id}/regenerate").status_code == 200


# --- Reasoning factors -------------------------------------------------------


def test_factors_follow_the_outfit(authed_client, db):
    user = authed_client.test_user
    top = make_wardrobe_item(db, user, name="Top", category="tops", color_name="black")
    bottom = make_wardrobe_item(
        db, user, name="Trousers", category="bottoms", color_name="navy"
    )
    outfit = make_outfit(db, user, items=[top, bottom], occasion="work")
    outfit.weather_context = {"temp_c": 7.2, "feels_like_c": 4, "condition": "Cloudy"}
    db.commit()

    factors = authed_client.get(f"/api/v1/outfits/{outfit.id}/reasoning").json()["factors"]
    assert "Dressed for 7°, cloudy" in factors
    assert "Right for work" in factors
    assert "Colour harmony" in factors  # neutrals only
    assert "Wardrobe rotation" in factors  # never worn

    # Worn yesterday, two bright accents: neither of those chips.
    for it, colour in ((top, "red"), (bottom, "green")):
        it.last_worn = user_today(user) - timedelta(days=1)
        it.color_name = colour
    outfit.items = [{**i, "color_name": c} for i, c in zip(outfit.items, ("red", "green"))]
    db.commit()
    factors = authed_client.get(f"/api/v1/outfits/{outfit.id}/reasoning").json()["factors"]
    assert "Colour harmony" not in factors
    assert "Wardrobe rotation" not in factors
