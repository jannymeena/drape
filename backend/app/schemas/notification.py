"""Notifications feed wire shapes (BACKEND_CHANGES 1.0)."""
from __future__ import annotations

from datetime import datetime
from typing import Any, Optional
from uuid import UUID

from pydantic import BaseModel


class NotificationOut(BaseModel):
    id: UUID
    kind: str  # referral | streak | limit_reached (the app ignores kinds it doesn't know)
    title: str
    body: str
    data: Optional[dict[str, Any]] = None
    created_at: datetime
    read: bool


class ReminderContextOut(BaseModel):
    """For the reminders the app schedules on the phone itself."""

    streak_days: int
    logged_today: bool


class NotificationFeed(BaseModel):
    items: list[NotificationOut]
    unread_count: int
    reminders: ReminderContextOut
