"""The in-app Notifications feed (BACKEND_CHANGES 1.0).

Entries are written by the events that deserve one and read by the app when
the user opens it — nothing is pushed to the phone (the app schedules its own
reminders). Producers:

- `referral_joined` — a friend who used the user's link activated.
- `streak_milestone` — a logging streak reached STREAK_MILESTONES days.
- `limit_reached` — this week's free allowance ran out.

`add` never commits unless asked and never raises for a duplicate: an entry
with the same `dedupe_key` is skipped, so retries and repeat triggers are
safe. Entries older than RETENTION_DAYS are dropped as new ones arrive and
never listed.
"""
from __future__ import annotations

from dataclasses import dataclass
from datetime import date, datetime, timedelta, timezone
from typing import Optional
from uuid import UUID

import structlog
from sqlalchemy import delete, func, select, update
from sqlalchemy.orm import Session

from app.core.localtime import user_today
from app.db.models import Notification, StreakTracking, User

_log = structlog.get_logger("notifications")

RETENTION_DAYS = 30
LIST_LIMIT = 50
STREAK_MILESTONES = (3, 7, 14, 30, 50, 100, 365)


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _cutoff() -> datetime:
    return _now() - timedelta(days=RETENTION_DAYS)


def add(
    db: Session,
    *,
    user_id: UUID,
    kind: str,
    title: str,
    body: str,
    data: Optional[dict] = None,
    dedupe_key: Optional[str] = None,
    commit: bool = False,
) -> Optional[Notification]:
    """Adds an entry; returns None when [dedupe_key] already landed."""
    if dedupe_key is not None:
        seen = db.scalar(
            select(Notification.id).where(
                Notification.user_id == user_id,
                Notification.dedupe_key == dedupe_key,
            )
        )
        if seen is not None:
            return None
    db.execute(
        delete(Notification).where(
            Notification.user_id == user_id, Notification.created_at < _cutoff()
        )
    )
    row = Notification(
        user_id=user_id,
        kind=kind,
        title=title[:120],
        body=body[:300],
        data=data,
        dedupe_key=dedupe_key,
    )
    db.add(row)
    db.flush()
    if commit:
        db.commit()
    _log.info("notification.added", user_id=str(user_id), kind=kind)
    return row


@dataclass(frozen=True)
class Feed:
    items: list[Notification]
    unread_count: int


@dataclass(frozen=True)
class ReminderContext:
    """What the app needs to schedule its own evening streak reminder."""

    streak_days: int  # the live streak (0 once a day was missed)
    logged_today: bool


def reminder_context(db: Session, *, user: User) -> ReminderContext:
    row = db.scalar(select(StreakTracking).where(StreakTracking.user_id == user.id))
    if row is None or row.last_logged_date is None:
        return ReminderContext(streak_days=0, logged_today=False)
    today = user_today(user, now_utc=_now())
    days_since = (today - row.last_logged_date).days
    if days_since == 0:
        return ReminderContext(streak_days=row.current_streak, logged_today=True)
    if days_since == 1:  # still alive until today ends
        return ReminderContext(streak_days=row.current_streak, logged_today=False)
    return ReminderContext(streak_days=0, logged_today=False)


def feed(db: Session, *, user_id: UUID) -> Feed:
    """Newest first, the last RETENTION_DAYS only."""
    recent = (
        Notification.user_id == user_id,
        Notification.created_at >= _cutoff(),
    )
    items = list(
        db.scalars(
            select(Notification)
            .where(*recent)
            .order_by(Notification.created_at.desc(), Notification.id)
            .limit(LIST_LIMIT)
        )
    )
    unread = int(
        db.scalar(
            select(func.count(Notification.id)).where(
                *recent, Notification.read_at.is_(None)
            )
        )
        or 0
    )
    return Feed(items=items, unread_count=unread)


def mark_read(db: Session, *, user_id: UUID, notification_id: UUID) -> bool:
    row = db.scalar(
        select(Notification).where(
            Notification.id == notification_id, Notification.user_id == user_id
        )
    )
    if row is None:
        return False
    if row.read_at is None:
        row.read_at = _now()
        db.commit()
    return True


def mark_all_read(db: Session, *, user_id: UUID) -> int:
    result = db.execute(
        update(Notification)
        .where(Notification.user_id == user_id, Notification.read_at.is_(None))
        .values(read_at=_now())
    )
    db.commit()
    return int(result.rowcount or 0)


# ---------------------------------------------------------------------------
# Producers
# ---------------------------------------------------------------------------


def referral_joined(
    db: Session,
    *,
    inviter_id: UUID,
    friend_id: UUID,
    friend_name: str,
    activated: int,
    reward_every: int,
    rewarded: bool,
) -> None:
    """A friend activated: their name, and progress to the next free month."""
    into_tier = activated % reward_every
    if rewarded:
        body = "That's a free month of Pro — it's on your account now."
    else:
        left = reward_every - into_tier
        body = (
            f"{into_tier} of {reward_every} friends activated. "
            f"{left} more for a free month of Pro."
        )
    add(
        db,
        user_id=inviter_id,
        kind="referral",
        title=f"{friend_name} joined with your link",
        body=body,
        data={
            "progress": reward_every if rewarded else into_tier,
            "goal": reward_every,
            "route": "invite",
        },
        dedupe_key=f"referral:{friend_id}",
    )


def streak_milestone(
    db: Session, *, user_id: UUID, days: int, started: Optional[date]
) -> None:
    """Logged an outfit [days] days running — only at STREAK_MILESTONES."""
    if days not in STREAK_MILESTONES:
        return
    if days % 7 == 0 and days < 365:
        span = "a week" if days == 7 else f"{days // 7} weeks"
    else:
        span = "a year" if days == 365 else f"{days} days"
    add(
        db,
        user_id=user_id,
        kind="streak",
        title=f"{days}-day streak!",
        body=f"You have logged an outfit every day for {span}.",
        data={"days": days, "route": "share_streak"},
        dedupe_key=f"streak:{started.isoformat() if started else 'na'}:{days}",
    )


def limit_reached(
    db: Session, *, user_id: UUID, resource: str, message: str
) -> None:
    """This week's free allowance for [resource] ran out (once per week)."""
    year, week, _ = _now().isocalendar()
    add(
        db,
        user_id=user_id,
        kind="limit_reached",
        title="You've hit this week's free limit",
        body=message,
        data={"resource": resource, "route": "pro"},
        dedupe_key=f"limit:{resource}:{year}-W{week:02d}",
        commit=True,
    )
