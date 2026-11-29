"""Profile hub edit sheets: GET / PATCH /profile/style-profile — one answer at
a time, in the Style Blueprint's vocabularies, with "last changed" stamps,
and today's looks restyled when an answer that shapes them changes."""
from __future__ import annotations

from app.db.models import DayStylingRun
from app.services import outfit_service
from tests.factories import make_outfit, make_today_plan, make_wardrobe_item

URL = "/api/v1/profile/style-profile"


def test_patch_writes_only_what_was_sent(authed_client, db):
    authed_client.post(
        "/api/v1/profile/style-blueprint/fit",
        json={"body_shape": "hourglass", "fit_tops": "regular", "fit_bottoms": "relaxed"},
    )
    r = authed_client.patch(URL, json={"body_shape": "rectangle"})
    assert r.status_code == 200, r.text
    body = r.json()
    sp = body["style_profile"]
    assert sp["body_shape"] == "rectangle"
    assert sp["fit_tops"] == "regular" and sp["fit_bottoms"] == "relaxed"
    assert set(body["changed_at"]) == {"body_shape"}
    assert authed_client.get(URL).json()["style_profile"]["body_shape"] == "rectangle"


def test_identity_goals_and_personalize_live_on_the_user(authed_client, db):
    r = authed_client.patch(
        URL,
        json={
            "shopping_style": "mens",
            "age_range": "25-34",
            "style_goals": ["polished", "polished"],
            "personalize": False,
        },
    )
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["shopping_style"] == "mens" and body["age_range"] == "25-34"
    assert body["style_goals"] == ["polished"]  # de-duplicated
    assert body["personalize"] is False
    db.refresh(authed_client.test_user)
    assert authed_client.test_user.personalize is False


def test_new_profile_fields(authed_client):
    r = authed_client.patch(
        URL,
        json={
            "sizes": {"tops": "S", "bottoms": "28"},
            "budget_band": "50_150",
            "budget_filter": True,
        },
    )
    assert r.status_code == 200, r.text
    sp = r.json()["style_profile"]
    assert sp["sizes"] == {"tops": "S", "bottoms": "28", "dresses": None, "shoes": None}
    assert sp["budget_band"] == "50_150" and sp["budget_filter"] is True
    assert r.json()["restyled"] is False  # shopping only


def test_not_working_clears_the_dress_code(authed_client):
    authed_client.patch(URL, json={"occupations": ["marketing"], "dress_code": "business_casual"})
    r = authed_client.patch(URL, json={"occupations": ["not_working"]})
    sp = r.json()["style_profile"]
    assert sp["occupations"] == ["not_working"] and sp["dress_code"] is None


def test_unknown_values_are_rejected(authed_client):
    assert authed_client.patch(URL, json={"body_shape": "pear"}).status_code == 422
    assert authed_client.patch(URL, json={"budget_band": "cheap"}).status_code == 422
    assert authed_client.patch(URL, json={"skin_shade": 11}).status_code == 422


def test_a_styling_answer_restyles_today(authed_client, db):
    user = authed_client.test_user
    make_today_plan(db, user)
    items = [
        make_wardrobe_item(db, user, name="Shirt", category="tops"),
        make_wardrobe_item(db, user, name="Trousers", category="bottoms"),
    ]
    make_outfit(db, user, items=items, slot=0, day_occasion="work_day", dress_level="business")
    assert outfit_service.todays_outfits(db, user=user)

    r = authed_client.patch(URL, json={"color_palettes": ["earth_tones"]})
    assert r.json()["restyled"] is True
    db.expire_all()
    assert outfit_service.todays_outfits(db, user=user) == []
    assert db.query(DayStylingRun).filter_by(user_id=user.id).count() == 0


def test_what_was_worn_today_stays(authed_client, db):
    user = authed_client.test_user
    make_today_plan(db, user)
    items = [make_wardrobe_item(db, user, name="Shirt", category="tops")]
    make_outfit(
        db, user, items=items, slot=0, day_occasion="work_day", dress_level="business",
        is_logged=True,
    )
    r = authed_client.patch(URL, json={"color_palettes": ["earth_tones"]})
    assert r.json()["restyled"] is False
    db.expire_all()
    assert outfit_service.todays_outfits(db, user=user)


def test_personalize_off_leaves_the_profile_out_of_prompts(db, make_user):
    from app.services import outfit_service as svc

    user = make_user()
    user.shopping_style = "womens"
    user.age_range = "25-34"
    user.style_goals = ["polished"]
    user.style_profile = {"body_shape": "hourglass", "color_palettes": ["earth_tones"]}
    db.commit()
    on = svc._wearer(db, user=user)
    assert on["style_profile"] and on["age_range"] == "25-34"

    user.personalize = False
    db.commit()
    off = svc._wearer(db, user=user)
    assert off["shopping_style"] == "womens"
    assert off["style_profile"] is None and off["age_range"] is None
    assert off["style_goals"] is None and off["fit"] is None
