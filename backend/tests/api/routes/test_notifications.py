"""The in-app Notifications feed: listing, read state, retention, dedupe, and
the three producers (referral activation, streak milestone, weekly limit)."""
from __future__ import annotations

from datetime import datetime, timedelta, timezone

from sqlalchemy import select

from app.api.routes.today import _translate_usage
from app.db.models import Notification, StreakTracking
from app.services import notification_service, referral_service
from app.services.usage_service import UsageError
from tests.factories import make_outfit, make_starter_wardrobe, make_wardrobe_item


def _feed(client):
    r = client.get("/api/v1/notifications")
    assert r.status_code == 200, r.text
    return r.json()


def test_empty_feed(authed_client):
    assert _feed(authed_client) == {
        "items": [],
        "unread_count": 0,
        "reminders": {"streak_days": 0, "logged_today": False},
    }


def test_reminder_context_follows_the_streak(authed_client, db):
    _log_with_streak(authed_client, db, streak_before=4)
    assert _feed(authed_client)["reminders"] == {"streak_days": 5, "logged_today": True}

    # Logged yesterday, not yet today: still alive, at risk tonight.
    streak = db.scalar(
        select(StreakTracking).where(StreakTracking.user_id == authed_client.test_user.id)
    )
    streak.last_logged_date -= timedelta(days=1)
    db.commit()
    assert _feed(authed_client)["reminders"] == {"streak_days": 5, "logged_today": False}

    # A day missed: the streak is gone.
    streak.last_logged_date -= timedelta(days=1)
    db.commit()
    assert _feed(authed_client)["reminders"] == {"streak_days": 0, "logged_today": False}


def test_newest_first_with_unread_count(authed_client, db):
    uid = authed_client.test_user.id
    notification_service.add(db, user_id=uid, kind="streak", title="Old", body="b")
    db.commit()
    notification_service.add(db, user_id=uid, kind="referral", title="New", body="b")
    db.commit()

    feed = _feed(authed_client)
    assert [n["title"] for n in feed["items"]] == ["New", "Old"]
    assert feed["unread_count"] == 2
    assert all(n["read"] is False for n in feed["items"])


def test_mark_one_and_all_read(authed_client, db):
    uid = authed_client.test_user.id
    a = notification_service.add(db, user_id=uid, kind="streak", title="A", body="b")
    notification_service.add(db, user_id=uid, kind="streak", title="B", body="b")
    db.commit()

    r = authed_client.post(f"/api/v1/notifications/{a.id}/read")
    assert r.status_code == 204
    feed = _feed(authed_client)
    assert feed["unread_count"] == 1
    assert {n["title"]: n["read"] for n in feed["items"]} == {"A": True, "B": False}

    assert authed_client.post("/api/v1/notifications/read-all").status_code == 204
    assert _feed(authed_client)["unread_count"] == 0


def test_another_users_entry_is_invisible_and_unmarkable(
    client, db, make_user, auth_headers
):
    alice = make_user(email="alice@example.com")
    bob = make_user(email="bob@example.com")
    n = notification_service.add(db, user_id=alice.id, kind="streak", title="A", body="b")
    db.commit()

    r = client.get("/api/v1/notifications", headers=auth_headers(bob))
    assert r.json()["items"] == []
    r = client.post(f"/api/v1/notifications/{n.id}/read", headers=auth_headers(bob))
    assert r.status_code == 404
    db.refresh(n)
    assert n.read_at is None


def test_entries_older_than_30_days_drop_off(authed_client, db):
    uid = authed_client.test_user.id
    old = notification_service.add(db, user_id=uid, kind="streak", title="Old", body="b")
    old.created_at = datetime.now(timezone.utc) - timedelta(days=31)
    db.commit()
    assert _feed(authed_client)["items"] == []

    # …and are deleted when the next one arrives.
    notification_service.add(db, user_id=uid, kind="streak", title="New", body="b")
    db.commit()
    titles = db.scalars(select(Notification.title).where(Notification.user_id == uid))
    assert list(titles) == ["New"]


def test_same_dedupe_key_lands_once(db, make_user):
    user = make_user()
    first = notification_service.add(
        db, user_id=user.id, kind="streak", title="A", body="b", dedupe_key="k"
    )
    again = notification_service.add(
        db, user_id=user.id, kind="streak", title="A", body="b", dedupe_key="k"
    )
    db.commit()
    assert first is not None and again is None


# --- producers --------------------------------------------------------------


def test_a_friend_activating_tells_the_inviter(db, make_user):
    inviter = make_user(email="a@example.com", display_name="Kugan R")
    friend = make_user(email="b@example.com", display_name="Maya Thompson")
    referral_service.claim(db, user=friend, code=referral_service.code_for(db, user=inviter))
    db.commit()
    for i in range(5):
        make_wardrobe_item(db, friend, name=f"P{i}")
    referral_service.on_wardrobe_change(db, user=friend)
    referral_service.on_wardrobe_change(db, user=friend)  # no second entry
    db.commit()

    feed = notification_service.feed(db, user_id=inviter.id)
    assert len(feed.items) == 1
    n = feed.items[0]
    assert n.kind == "referral"
    assert n.title == "Maya T. joined with your link"
    assert n.body == "1 of 10 friends activated. 9 more for a free month of Pro."
    assert n.data == {"progress": 1, "goal": 10, "route": "invite"}
    assert notification_service.feed(db, user_id=friend.id).items == []


def test_the_tenth_friend_announces_the_free_month(db, make_user):
    inviter = make_user(email="a@example.com", display_name="Kugan R")
    code = referral_service.code_for(db, user=inviter)
    for n in range(10):
        friend = make_user(email=f"f{n}@example.com", display_name=f"Friend {n}")
        referral_service.claim(db, user=friend, code=code)
        for i in range(5):
            make_wardrobe_item(db, friend, name=f"P{i}")
        referral_service.on_wardrobe_change(db, user=friend)
        db.commit()

    newest = notification_service.feed(db, user_id=inviter.id).items[0]
    assert newest.body == "That's a free month of Pro — it's on your account now."
    assert newest.data["progress"] == 10


def _log_with_streak(authed_client, db, *, streak_before: int):
    """Logs an outfit when yesterday ended a [streak_before]-day streak."""
    user = authed_client.test_user
    items = make_starter_wardrobe(db, user, count=4)
    first = make_outfit(db, user, items=items, occasion="work")
    authed_client.post(f"/api/v1/outfits/{first.id}/log")
    streak = db.scalar(select(StreakTracking).where(StreakTracking.user_id == user.id))
    streak.last_logged_date = streak.last_logged_date - timedelta(days=1)
    streak.current_streak = streak_before
    db.commit()
    second = make_outfit(db, user, items=items, occasion="casual")
    r = authed_client.post(f"/api/v1/outfits/{second.id}/log")
    assert r.status_code == 200, r.text
    return r.json()


def test_a_streak_milestone_lands_in_the_feed(authed_client, db):
    body = _log_with_streak(authed_client, db, streak_before=6)
    assert body["current_streak"] == 7
    feed = _feed(authed_client)
    assert [(n["kind"], n["title"]) for n in feed["items"]] == [
        ("streak", "7-day streak!")
    ]
    assert feed["items"][0]["body"] == "You have logged an outfit every day for a week."


def test_an_ordinary_streak_day_adds_nothing(authed_client, db):
    _log_with_streak(authed_client, db, streak_before=4)  # → 5, not a milestone
    assert _feed(authed_client)["items"] == []


def test_hitting_the_weekly_limit_lands_once_per_week(db, make_user):
    user = make_user()
    err = UsageError(
        "limit_reached", "You've used all 21 outfits this week.", resource="outfits"
    )
    _translate_usage(err, db=db, user=user)
    _translate_usage(err, db=db, user=user)

    items = notification_service.feed(db, user_id=user.id).items
    assert len(items) == 1
    assert items[0].kind == "limit_reached"
    assert items[0].body == "You've used all 21 outfits this week."
    assert items[0].data == {"resource": "outfits", "route": "pro"}
