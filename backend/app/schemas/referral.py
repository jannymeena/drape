"""Invite & Earn — the inviter's link, progress towards the next free month
of Pro, and the friends who joined."""
from __future__ import annotations

from datetime import datetime

from pydantic import BaseModel


class ReferralFriend(BaseModel):
    name: str  # "Maya T."
    joined_at: datetime
    activated: bool
    activated_at: datetime | None = None
    items_to_go: int  # pieces still to add before they count (0 once activated)


class ReferralProgress(BaseModel):
    code: str
    link: str
    activated: int  # all-time activated friends
    goal: int  # friends per free month
    in_cycle: int  # towards the next month, 0..goal-1
    rewards_granted: int  # free months earned so far
    pro_granted_until: datetime | None = None
    activation_items: int  # pieces a friend adds to count
    friends: list[ReferralFriend]
