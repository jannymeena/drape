"""Profile hub — read and edit the style profile one answer at a time (the
About You / Your Style edit sheets). Same vocabularies as the Style
Blueprint onboarding steps."""
from __future__ import annotations

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.api.dependencies.auth import get_current_user
from app.db.models import User
from app.db.session import get_db
from app.schemas.profile import StyleProfileUpdate, StyleProfileView
from app.services import profile_service

router = APIRouter()


@router.get("/style-profile", response_model=StyleProfileView)
def get_style_profile(user: User = Depends(get_current_user)) -> StyleProfileView:
    return profile_service.style_profile_view(user)


@router.patch("/style-profile", response_model=StyleProfileView)
def update_style_profile(
    payload: StyleProfileUpdate,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> StyleProfileView:
    """Writes only the fields sent; `restyled` says today's looks are being
    made again from the new answers."""
    return profile_service.update_style_profile(db, user=user, payload=payload)
