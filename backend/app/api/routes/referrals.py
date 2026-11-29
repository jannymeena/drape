"""Invite & Earn (profile hub → "Invite friends, earn a month of Pro")."""
from __future__ import annotations

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.api.dependencies.auth import get_current_user
from app.db.models import User
from app.db.session import get_db
from app.schemas.referral import ReferralFriend, ReferralProgress
from app.services import referral_service

router = APIRouter(prefix="/referrals", tags=["referrals"])


@router.get("", response_model=ReferralProgress)
def get_referrals(
    db: Session = Depends(get_db), user: User = Depends(get_current_user)
) -> ReferralProgress:
    p = referral_service.progress(db, user=user)
    return ReferralProgress(
        code=p.code,
        link=p.link,
        activated=p.activated,
        goal=p.goal,
        in_cycle=p.in_cycle,
        rewards_granted=p.rewards_granted,
        pro_granted_until=p.pro_granted_until,
        activation_items=referral_service.ACTIVATION_ITEMS,
        friends=[
            ReferralFriend(
                name=f.name,
                joined_at=f.joined_at,
                activated=f.activated_at is not None,
                activated_at=f.activated_at,
                items_to_go=f.items_to_go,
            )
            for f in p.friends
        ],
    )
