"""GET /profile/hub — the Profile tab in one call."""
from __future__ import annotations

from fastapi import APIRouter, Depends, File, HTTPException, UploadFile, status
from sqlalchemy.orm import Session

from app.api.dependencies.auth import get_current_user
from app.api.dependencies.providers import get_encryptor, get_image_storage
from app.db.models import User
from app.db.session import get_db
from app.schemas.profile_hub import (
    HubAccount,
    HubPlan,
    HubReferral,
    ProfileHubResponse,
)
from app.schemas.settings import SettingsResponse
from app.services import profile_hub_service, profile_service
from app.schemas.user import UserResponse
from app.services.providers.crypto.base import Encryptor
from app.services.providers.image.base import ImageStorageProvider

router = APIRouter()


@router.get("/hub", response_model=ProfileHubResponse)
def get_hub(
    db: Session = Depends(get_db),
    encryptor: Encryptor = Depends(get_encryptor),
    user: User = Depends(get_current_user),
) -> ProfileHubResponse:
    h = profile_hub_service.hub(db, encryptor=encryptor, user=user)
    return ProfileHubResponse(
        account=HubAccount(
            display_name=user.display_name,
            email=user.email,
            auth_method=user.auth_method.value,
            avatar_url=user.avatar_url,
            member_since=user.created_at,
        ),
        plan=HubPlan(is_pro=h.plan.is_pro, source=h.plan.source, pro_until=h.plan.pro_until),
        percent_complete=h.percent_complete,
        next_nudge=h.next_nudge,
        style=profile_service.style_profile_view(user),
        measurements_added=h.measurements_added,
        measurements_complete=h.measurements_complete,
        use_measurements_for_fit=user.use_measurements_for_fit,
        settings=SettingsResponse.model_validate(h.settings),
        referral=HubReferral(
            activated=h.referral.activated, in_cycle=h.referral.in_cycle, goal=h.referral.goal
        ),
    )


_PHOTO_TYPES = {"image/jpeg", "image/png", "image/webp"}
_MAX_PHOTO_BYTES = 8 * 1024 * 1024


@router.post("/photo", response_model=UserResponse)
async def set_photo(
    file: UploadFile = File(...),
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
    storage: ImageStorageProvider = Depends(get_image_storage),
) -> UserResponse:
    """Profile photo (already cropped by the app). Stored as a 512px square;
    never analysed — body-shape photos are a separate, ephemeral flow."""
    if file.content_type not in _PHOTO_TYPES:
        raise HTTPException(
            status_code=status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
            detail={"code": "bad_type", "message": "Use a JPEG, PNG or WebP photo."},
        )
    content = await file.read()
    if not content or len(content) > _MAX_PHOTO_BYTES:
        raise HTTPException(
            status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
            detail={"code": "bad_size", "message": "That photo is too large."},
        )
    try:
        profile_service.set_photo(db, user=user, storage=storage, content=content)
    except profile_service.PhotoError as e:
        raise HTTPException(status_code=400, detail={"code": e.code, "message": str(e)})
    return UserResponse.model_validate(user)


@router.delete("/photo", response_model=UserResponse)
def remove_photo(
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
    storage: ImageStorageProvider = Depends(get_image_storage),
) -> UserResponse:
    profile_service.remove_photo(db, user=user, storage=storage)
    return UserResponse.model_validate(user)
