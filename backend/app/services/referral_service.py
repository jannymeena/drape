"""Invite & Earn — friends join with the user's link or code; a friend is
*activated* once they've added ACTIVATION_ITEMS pieces of their own; every
REWARD_EVERY activations earn the inviter a month of Pro.

- Each user's code is minted on first read (`code_for`): letters from their
  name plus digits, e.g. KUGAN7. The link is `invite_url_template`.
- Signup claims a code (`claim`): the new user's `referred_by_id`. Never
  their own code, and only once.
- Every wardrobe change runs `on_wardrobe_change` (after the starter
  transition): it activates the friend and, when a multiple of
  REWARD_EVERY is reached, grants the inviter a month — `pro_granted_until`
  pushed REWARD_DAYS on from now or from the grant still running.
  `referral_rewards_granted` makes the grant idempotent.
"""
from __future__ import annotations

import re
import secrets
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from typing import Optional
from uuid import UUID

import structlog
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.config import settings
from app.db.models import User, WardrobeItem

_log = structlog.get_logger("referrals")

ACTIVATION_ITEMS = 5
REWARD_EVERY = 10
REWARD_DAYS = 30


def _now() -> datetime:
    return datetime.now(timezone.utc)


def code_for(db: Session, *, user: User) -> str:
    """The user's invite code, minted (and committed) the first time."""
    if user.referral_code:
        return user.referral_code
    stem = re.sub(r"[^A-Z]", "", (user.display_name or "").upper())[:6] or "ZOURA"
    for digits in (1, 1, 2, 2, 3, 3, 4):
        code = f"{stem}{secrets.randbelow(10 ** digits)}"
        taken = db.scalar(select(func.count(User.id)).where(User.referral_code == code))
        if not taken:
            user.referral_code = code
            db.commit()
            return code
    raise RuntimeError("couldn't mint a free referral code")


def link_for(code: str) -> str:
    return settings.invite_url_template.format(code=code)


def claim(db: Session, *, user: User, code: Optional[str]) -> bool:
    """Signup: link the new user to whoever owns [code]. Unknown codes, the
    user's own code and a second claim are ignored (signup never fails over
    a referral). The caller commits."""
    code = (code or "").strip().upper()
    if not code or user.referred_by_id is not None:
        return False
    inviter = db.scalar(select(User).where(User.referral_code == code))
    if inviter is None or inviter.id == user.id:
        return False
    user.referred_by_id = inviter.id
    _log.info("referral.claimed", user_id=str(user.id), inviter_id=str(inviter.id))
    return True


def _own_items(db: Session, user_id: UUID) -> int:
    return int(
        db.scalar(
            select(func.count(WardrobeItem.id)).where(
                WardrobeItem.user_id == user_id,
                WardrobeItem.is_starter_wardrobe.is_(False),
            )
        )
        or 0
    )


def _activated(db: Session, inviter_id: UUID) -> int:
    return int(
        db.scalar(
            select(func.count(User.id)).where(
                User.referred_by_id == inviter_id,
                User.referral_activated_at.is_not(None),
            )
        )
        or 0
    )


def on_wardrobe_change(db: Session, *, user: User) -> None:
    """Activate [user] as a friend at ACTIVATION_ITEMS own pieces, and reward
    their inviter. Activation sticks (deleting pieces later doesn't undo it).
    The caller commits."""
    if user.referred_by_id is None or user.referral_activated_at is not None:
        return
    if _own_items(db, user.id) < ACTIVATION_ITEMS:
        return
    user.referral_activated_at = _now()
    db.flush()
    inviter = db.get(User, user.referred_by_id)
    if inviter is None:
        return
    activated = _activated(db, inviter.id)
    earned = activated // REWARD_EVERY
    rewarded = inviter.referral_rewards_granted < earned
    while inviter.referral_rewards_granted < earned:
        start = max(_now(), inviter.pro_granted_until or _now())
        inviter.pro_granted_until = start + timedelta(days=REWARD_DAYS)
        inviter.referral_rewards_granted += 1
        _log.info(
            "referral.reward_granted",
            user_id=str(inviter.id),
            until=inviter.pro_granted_until.isoformat(),
        )
    # The inviter's feed: who joined, and how close the next free month is.
    from app.services import notification_service

    notification_service.referral_joined(
        db,
        inviter_id=inviter.id,
        friend_id=user.id,
        friend_name=_short_name(user.display_name),
        activated=activated,
        reward_every=REWARD_EVERY,
        rewarded=rewarded,
    )
    _log.info("referral.activated", user_id=str(user.id), inviter_id=str(inviter.id))


@dataclass(frozen=True)
class Friend:
    name: str  # first name + last initial ("Maya T.")
    joined_at: datetime
    activated_at: Optional[datetime]
    items_to_go: int  # until activated; 0 once activated


@dataclass(frozen=True)
class Progress:
    code: str
    link: str
    activated: int  # all-time
    goal: int  # REWARD_EVERY
    in_cycle: int  # activations towards the next month (0..goal-1)
    rewards_granted: int
    pro_granted_until: Optional[datetime]
    friends: list[Friend]


def _short_name(display_name: str) -> str:
    parts = (display_name or "").split()
    if not parts:
        return "A friend"
    if len(parts) == 1:
        return parts[0]
    return f"{parts[0]} {parts[-1][0].upper()}."


def progress(db: Session, *, user: User) -> Progress:
    code = code_for(db, user=user)
    friends_rows = db.scalars(
        select(User).where(User.referred_by_id == user.id).order_by(User.created_at.desc())
    ).all()
    friends = [
        Friend(
            name=_short_name(f.display_name),
            joined_at=f.created_at,
            activated_at=f.referral_activated_at,
            items_to_go=0
            if f.referral_activated_at
            else max(ACTIVATION_ITEMS - _own_items(db, f.id), 0),
        )
        for f in friends_rows
    ]
    activated = sum(1 for f in friends if f.activated_at)
    return Progress(
        code=code,
        link=link_for(code),
        activated=activated,
        goal=REWARD_EVERY,
        in_cycle=activated % REWARD_EVERY,
        rewards_granted=user.referral_rewards_granted,
        pro_granted_until=user.pro_granted_until,
        friends=friends,
    )
