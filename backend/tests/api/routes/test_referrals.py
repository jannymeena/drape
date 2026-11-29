"""Invite & Earn: codes, claiming one at signup, activation at 5 own pieces,
a month of Pro per 10 activated friends."""
from __future__ import annotations

from datetime import datetime, timedelta, timezone

from app.services import entitlement_service, referral_service
from tests.factories import make_wardrobe_item


def _signup(client, email, code=None):
    r = client.post(
        "/api/v1/auth/signup",
        json={
            "auth_method": "email",
            "email": email,
            "password": "password1",
            "display_name": "Maya Thompson",
            "agreed_to_terms": True,
            "agreed_to_privacy": True,
            "referral_code": code,
        },
    )
    assert r.status_code == 201, r.text
    return r.json()


def test_progress_mints_a_code_and_link(authed_client):
    body = authed_client.get("/api/v1/referrals").json()
    assert body["code"].startswith("TESTUS")
    assert body["link"].endswith(f"/join/{body['code']}")
    assert body["activated"] == 0 and body["goal"] == 10 and body["friends"] == []
    assert authed_client.get("/api/v1/referrals").json()["code"] == body["code"]  # stable


def test_signup_with_a_code_links_the_friend(authed_client, client, db):
    code = authed_client.get("/api/v1/referrals").json()["code"]
    _signup(client, "maya@example.com", code.lower())  # case-insensitive
    friends = authed_client.get("/api/v1/referrals").json()["friends"]
    assert [(f["name"], f["activated"], f["items_to_go"]) for f in friends] == [
        ("Maya T.", False, 5)
    ]


def test_unknown_code_never_blocks_signup(client):
    _signup(client, "solo@example.com", "NOPE123")


def test_activation_at_five_own_pieces(db, make_user):
    inviter = make_user(email="a@example.com", display_name="Kugan R")
    friend = make_user(email="b@example.com")
    referral_service.claim(db, user=friend, code=referral_service.code_for(db, user=inviter))
    db.commit()
    for i in range(4):
        make_wardrobe_item(db, friend, name=f"P{i}")
    make_wardrobe_item(db, friend, name="Starter", is_starter_wardrobe=True)
    referral_service.on_wardrobe_change(db, user=friend)
    assert friend.referral_activated_at is None  # starter pieces don't count
    make_wardrobe_item(db, friend, name="P5")
    referral_service.on_wardrobe_change(db, user=friend)
    assert friend.referral_activated_at is not None


def test_ten_activations_grant_a_month_of_pro(db, make_user):
    inviter = make_user(email="a@example.com", display_name="Kugan R")
    code = referral_service.code_for(db, user=inviter)
    assert not entitlement_service.is_pro(inviter)
    for n in range(10):
        friend = make_user(email=f"f{n}@example.com")
        referral_service.claim(db, user=friend, code=code)
        for i in range(5):
            make_wardrobe_item(db, friend, name=f"P{i}")
        referral_service.on_wardrobe_change(db, user=friend)
        db.commit()
    db.refresh(inviter)
    assert inviter.referral_rewards_granted == 1
    assert inviter.pro_granted_until > datetime.now(timezone.utc) + timedelta(days=29)
    assert entitlement_service.is_pro(inviter)
    p = referral_service.progress(db, user=inviter)
    assert p.activated == 10 and p.in_cycle == 0 and p.rewards_granted == 1


def test_a_grant_runs_out(make_user):
    user = make_user()
    user.pro_granted_until = datetime.now(timezone.utc) - timedelta(minutes=1)
    assert not entitlement_service.is_pro(user)


def test_own_code_is_ignored(db, make_user):
    user = make_user()
    assert not referral_service.claim(db, user=user, code=referral_service.code_for(db, user=user))
