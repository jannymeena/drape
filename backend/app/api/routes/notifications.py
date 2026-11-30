"""The in-app Notifications feed: list, mark one read, mark all read."""
from __future__ import annotations

from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app.api.dependencies.auth import get_current_user
from app.db.models import User
from app.db.session import get_db
from app.schemas.notification import (
    NotificationFeed,
    NotificationOut,
    ReminderContextOut,
)
from app.services import notification_service

router = APIRouter(prefix="/notifications", tags=["notifications"])


@router.get("", response_model=NotificationFeed)
def list_notifications(
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> NotificationFeed:
    """Newest first, the last 30 days — plus what the app needs to schedule
    its own streak reminder."""
    feed = notification_service.feed(db, user_id=user.id)
    ctx = notification_service.reminder_context(db, user=user)
    return NotificationFeed(
        items=[
            NotificationOut(
                id=n.id,
                kind=n.kind,
                title=n.title,
                body=n.body,
                data=n.data,
                created_at=n.created_at,
                read=n.read_at is not None,
            )
            for n in feed.items
        ],
        unread_count=feed.unread_count,
        reminders=ReminderContextOut(
            streak_days=ctx.streak_days, logged_today=ctx.logged_today
        ),
    )


@router.post("/read-all", status_code=status.HTTP_204_NO_CONTENT)
def mark_all_read(
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> None:
    notification_service.mark_all_read(db, user_id=user.id)


@router.post("/{notification_id}/read", status_code=status.HTTP_204_NO_CONTENT)
def mark_read(
    notification_id: UUID,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> None:
    if not notification_service.mark_read(
        db, user_id=user.id, notification_id=notification_id
    ):
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND, detail="Notification not found"
        )
