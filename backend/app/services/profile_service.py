"""Profile setup service — the 7-step Style Blueprint onboarding.

The onboarding step machine lives here. A single source of truth (`_NEXT`)
maps each step to the one that follows it; routes never hardcode transitions.

The flow is: eight blueprint screens (each posting one request model from
`app.schemas.profile`) → the blueprint reveal → the app. Body measurements
used to sit between style goals and the reveal; the 7-step redesign moved them
out of onboarding entirely — they're now entered from the Shop/Profile tabs
via `POST /profile/measurements`, and the measurement services no longer
participate in this chain.

Steps 2-8 write into the `users.style_profile` JSONB blob one step at a time
via `_merge_style_profile`; step 1 and step 8 also write the dedicated
`shopping_style` / `age_range` / `style_goals` columns.
"""
from __future__ import annotations

from datetime import datetime, timezone

import structlog
from pydantic import ValidationError
from sqlalchemy.orm import Session

from app.db.models import Profile, User
from app.services import measurements_service, outfit_service
from app.services.providers.crypto.base import Encryptor
from app.services.providers.image.base import ImageStorageProvider
from app.schemas.profile import (
    OnboardingStatusResponse,
    OnboardingStep,
    SaveProgressRequest,
    StyleBlueprintAestheticsRequest,
    StyleBlueprintColorRequest,
    StyleBlueprintFitRequest,
    StyleBlueprintGoalsRequest,
    StyleBlueprintIdentityRequest,
    StyleBlueprintPalettesRequest,
    StyleBlueprintShoppingRequest,
    StyleBlueprintWorkRequest,
    STYLING_FIELDS,
    StyleProfileResponse,
    StyleProfileUpdate,
    StyleProfileView,
)

_log = structlog.get_logger("profile")


# The linear blueprint flow. Save-progress reads from this map to compute
# "where to resume"; bulk submit endpoints overwrite onboarding_last_step
# directly when they finish.
_NEXT: dict[str, OnboardingStep] = {
    "style_blueprint_1": "style_blueprint_2",
    "style_blueprint_2": "style_blueprint_3",
    "style_blueprint_3": "style_blueprint_4",
    "style_blueprint_4": "style_blueprint_5",
    "style_blueprint_5": "style_blueprint_6",
    "style_blueprint_6": "style_blueprint_7",
    "style_blueprint_7": "style_blueprint_8",
    "style_blueprint_8": "style_blueprint_reveal",
    "style_blueprint_reveal": "today_dashboard",
}

# Pre-redesign step ids. A session that paused mid-way through the old
# 15-screen flow restarts the blueprint rather than resuming into screens that
# no longer chain — safe here because the redesign landed pre-prod, with no
# live users to strand. Remove once no stored `onboarding_last_step` uses them.
_LEGACY_STEPS: frozenset[str] = frozenset(
    {
        "shopping_style_selection",
        "age_range",
        "style_goals",
        "pre_measurement_intro",
        *(f"measurements_step_{i}" for i in range(1, 9)),
        "avatar_reveal",
    }
)

_FIRST_STEP: OnboardingStep = "style_blueprint_1"
_DASHBOARD: OnboardingStep = "today_dashboard"


class ProfileError(Exception):
    """Domain-level profile failure. Routes translate to 4xx."""

    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code


def next_step(user: User) -> OnboardingStep:
    """Where the client should send the user next."""
    if user.onboarding_completed:
        return _DASHBOARD
    last = user.onboarding_last_step
    if last is None or last in _LEGACY_STEPS:
        return _FIRST_STEP
    # An unrecognized step name (a rolled-back client, a hand-edited row) falls
    # back to the dashboard rather than 500 — the client can recover.
    return _NEXT.get(last, _DASHBOARD)


def _advance(user: User, completed_step: str) -> OnboardingStep:
    user.onboarding_last_step = completed_step
    return _NEXT.get(completed_step, _DASHBOARD)


def _merge_style_profile(user: User, values: dict) -> None:
    """Merge one step's answers into `users.style_profile`.

    Rebinds the attribute rather than mutating in place — SQLAlchemy doesn't
    track in-place edits of a plain JSONB dict, so a mutation would be silently
    dropped on commit.
    """
    merged = dict(user.style_profile or {})
    merged.update(values)
    user.style_profile = merged


def _dedup(values: list[str]) -> list[str]:
    """De-dup while preserving order — clients sometimes double-tap a chip."""
    seen: dict[str, None] = {}
    for value in values:
        seen.setdefault(value, None)
    return list(seen.keys())


def _style_profile(blob: dict | None) -> StyleProfileResponse:
    """The saved answers, as the current step screens ask them. Keys from
    earlier versions of the flow are ignored, and a value that no longer
    validates (an option since retired) reads as unanswered rather than
    failing the whole status."""
    values = dict(blob or {})
    while True:
        try:
            return StyleProfileResponse(**values)
        except ValidationError as e:
            bad = {err["loc"][0] for err in e.errors() if err["loc"]}
            if not bad & values.keys():
                raise
            for key in bad:
                values.pop(key, None)


def set_blueprint_identity(
    db: Session, *, user: User, payload: StyleBlueprintIdentityRequest
) -> OnboardingStep:
    """Step 1 — shopping style (required) + age range (nullable = skipped)."""
    user.shopping_style = payload.shopping_style
    user.age_range = payload.age_range
    nxt = _advance(user, "style_blueprint_1")
    db.commit()
    _log.info(
        "profile.blueprint.identity",
        user_id=str(user.id),
        shopping_style=payload.shopping_style,
        age_skipped=payload.age_range is None,
    )
    return nxt


def set_blueprint_fit(
    db: Session, *, user: User, payload: StyleBlueprintFitRequest
) -> OnboardingStep:
    """Step 2 — body shape + how tops and bottoms should sit."""
    _merge_style_profile(
        user,
        {
            "body_shape": payload.body_shape,
            "fit_tops": payload.fit_tops,
            "fit_bottoms": payload.fit_bottoms,
        },
    )
    nxt = _advance(user, "style_blueprint_2")
    db.commit()
    _log.info("profile.blueprint.fit", user_id=str(user.id), shape=payload.body_shape)
    return nxt


def set_blueprint_aesthetics(
    db: Session, *, user: User, payload: StyleBlueprintAestheticsRequest
) -> OnboardingStep:
    """Step 3 — the style card grid and the optional micro-aesthetic tags.
    Both reach the stylist prompt with the rest of the style profile."""
    aesthetics = _dedup(payload.style_aesthetics)
    micro = _dedup(payload.micro_aesthetics)
    _merge_style_profile(
        user, {"style_aesthetics": aesthetics, "micro_aesthetics": micro}
    )
    nxt = _advance(user, "style_blueprint_3")
    db.commit()
    _log.info(
        "profile.blueprint.aesthetics",
        user_id=str(user.id),
        count=len(aesthetics),
        micro_count=len(micro),
    )
    return nxt


def set_blueprint_color(
    db: Session, *, user: User, payload: StyleBlueprintColorRequest
) -> OnboardingStep:
    """Step 4 — skin shade + undertone (both null when skipped)."""
    _merge_style_profile(
        user, {"skin_shade": payload.skin_shade, "undertone": payload.undertone}
    )
    nxt = _advance(user, "style_blueprint_4")
    db.commit()
    _log.info(
        "profile.blueprint.color",
        user_id=str(user.id),
        skin_shade=payload.skin_shade,
        undertone=payload.undertone,
    )
    return nxt


def set_blueprint_palettes(
    db: Session, *, user: User, payload: StyleBlueprintPalettesRequest
) -> OnboardingStep:
    """Step 5 — palettes the user likes, and colours to keep away from."""
    palettes = _dedup(payload.color_palettes)
    avoid = _dedup(payload.avoid_colors)
    _merge_style_profile(user, {"color_palettes": palettes, "avoid_colors": avoid})
    nxt = _advance(user, "style_blueprint_5")
    db.commit()
    _log.info(
        "profile.blueprint.palettes",
        user_id=str(user.id),
        palettes=len(palettes),
        avoid=len(avoid),
    )
    return nxt


def set_blueprint_work(
    db: Session, *, user: User, payload: StyleBlueprintWorkRequest
) -> OnboardingStep:
    """Step 6 — work and lifestyle (the request model keeps it consistent:
    no dress code when not working, `occupation_other` only with `other`)."""
    _merge_style_profile(
        user,
        {
            "occupations": _dedup(payload.occupations),
            "occupation_other": payload.occupation_other,
            "dress_code": payload.dress_code,
            "day_formality": payload.day_formality,
            "impression_goal": payload.impression_goal,
        },
    )
    nxt = _advance(user, "style_blueprint_6")
    db.commit()
    _log.info(
        "profile.blueprint.work",
        user_id=str(user.id),
        occupations=payload.occupations,
        day_formality=payload.day_formality,
    )
    return nxt


def set_blueprint_shopping(
    db: Session, *, user: User, payload: StyleBlueprintShoppingRequest
) -> OnboardingStep:
    """Step 7 — shopping feelings (up to three), accessories, brand type."""
    feelings = _dedup(payload.shopping_feelings)
    _merge_style_profile(
        user,
        {
            "shopping_feelings": feelings,
            "accessories": payload.accessories,
            "brand_tier": payload.brand_tier,
        },
    )
    nxt = _advance(user, "style_blueprint_7")
    db.commit()
    _log.info(
        "profile.blueprint.shopping",
        user_id=str(user.id),
        feelings=feelings,
        brand_tier=payload.brand_tier,
    )
    return nxt


def set_blueprint_goals(
    db: Session, *, user: User, payload: StyleBlueprintGoalsRequest
) -> OnboardingStep:
    """Step 8 — the 3-month aspirations plus style goals. Goals keep their own
    column (they predate the blueprint and are read by starter-wardrobe
    matching); the aspirations join the blob."""
    user.style_goals = _dedup(payload.style_goals)
    feelings = _dedup(payload.three_month_feelings)
    _merge_style_profile(user, {"three_month_feelings": feelings})
    nxt = _advance(user, "style_blueprint_8")
    db.commit()
    _log.info(
        "profile.blueprint.goals",
        user_id=str(user.id),
        count=len(user.style_goals),
        feelings=feelings,
    )
    return nxt


def complete_blueprint(db: Session, *, user: User) -> OnboardingStep:
    """The reveal's "Build My Wardrobe" — the last step before the app."""
    nxt = _advance(user, "style_blueprint_reveal")
    db.commit()
    _log.info("profile.blueprint.revealed", user_id=str(user.id))
    return nxt


def save_progress(
    db: Session, *, user: User, payload: SaveProgressRequest
) -> OnboardingStep:
    """Record where the user paused. Doesn't write any domain fields —
    just snapshots the step pointer so the next session resumes there."""
    user.onboarding_last_step = payload.last_completed_step
    db.commit()
    _log.info(
        "profile.progress.saved",
        user_id=str(user.id),
        last_step=payload.last_completed_step,
    )
    return next_step(user)


def set_avatar(
    db: Session,
    *,
    user: User,
    storage: ImageStorageProvider,
    content: bytes,
    content_type: str,
) -> str:
    """Store an uploaded avatar image and point the user's profile at it.

    The avatar lives on the 1:1 `profiles` row (get-or-created here), so a user
    who never had a profile row still gets one. Returns the fetchable URL."""
    url = storage.upload(
        content=content,
        content_type=content_type,
        key_hint=f"avatars/{user.id}",
    )
    profile = user.profile
    if profile is None:
        profile = Profile(user_id=user.id)
        db.add(profile)
    profile.avatar_url = url
    db.commit()
    _log.info("profile.avatar.set", user_id=str(user.id))
    return url


def set_body_analysis(db: Session, *, user: User, analysis: dict) -> None:
    """Persist the §5.5 body/skin analysis derived from the avatar photo onto
    the user's 1:1 profile row (get-or-created, mirroring `set_avatar`)."""
    profile = user.profile
    if profile is None:
        profile = Profile(user_id=user.id)
        db.add(profile)
    profile.body_analysis = analysis
    db.commit()
    _log.info("profile.body_analysis.set", user_id=str(user.id))


def get_status(
    db: Session, *, encryptor: Encryptor, user: User
) -> OnboardingStatusResponse:
    steps_done, next_incomplete = measurements_service.step_progress(
        db, encryptor=encryptor, user=user
    )
    return OnboardingStatusResponse(
        onboarding_completed=user.onboarding_completed,
        onboarding_last_step=user.onboarding_last_step,
        next_step=next_step(user),
        shopping_style=user.shopping_style,
        age_range=user.age_range,
        style_goals=user.style_goals,
        style_profile=_style_profile(user.style_profile),
        measurement_steps_completed=steps_done,
        next_incomplete_step=next_incomplete,
    )


# ---------------------------------------------------------------------------
# Profile hub — edit one answer at a time
# ---------------------------------------------------------------------------

# Per-field "last changed" timestamps live inside the style_profile blob.
_CHANGED_AT = "_changed_at"
# Answers kept on the users row rather than in the blob.
_USER_COLUMNS = frozenset({"shopping_style", "age_range", "style_goals", "personalize"})


def style_profile_view(user: User, *, restyled: bool = False) -> StyleProfileView:
    blob = user.style_profile or {}
    changed = {
        k: datetime.fromisoformat(v) for k, v in (blob.get(_CHANGED_AT) or {}).items()
    }
    return StyleProfileView(
        shopping_style=user.shopping_style,
        age_range=user.age_range,
        style_goals=user.style_goals,
        personalize=user.personalize,
        style_profile=_style_profile(blob),
        changed_at=changed,
        restyled=restyled,
    )


def update_style_profile(
    db: Session, *, user: User, payload: StyleProfileUpdate
) -> StyleProfileView:
    """A profile edit sheet's save: writes only the fields sent, stamps when
    each changed, and — when an answer that shapes outfits changed —
    restyles today's looks."""
    values = payload.model_dump(exclude_unset=True, mode="json")
    if not values:
        return style_profile_view(user)
    occupations = values.get("occupations")
    if occupations is not None:
        # The same clean-up as the Blueprint's work step.
        if "not_working" in occupations:
            values["dress_code"] = None
        if "other" not in occupations:
            values["occupation_other"] = None
        elif values.get("occupation_other"):
            values["occupation_other"] = values["occupation_other"].strip()

    blob_values: dict = {}
    for key, value in values.items():
        if isinstance(value, list):
            value = _dedup(value)
        if key in _USER_COLUMNS:
            setattr(user, key, value)
        else:
            blob_values[key] = value
    now = datetime.now(timezone.utc).isoformat()
    changed = dict((user.style_profile or {}).get(_CHANGED_AT) or {})
    changed.update({key: now for key in values})
    _merge_style_profile(user, {**blob_values, _CHANGED_AT: changed})

    restyled = bool(STYLING_FIELDS & values.keys()) and outfit_service.restyle_today(
        db, user=user
    )
    db.commit()
    _log.info(
        "profile.style_profile.updated",
        user_id=str(user.id),
        fields=sorted(values),
        restyled=restyled,
    )
    return style_profile_view(user, restyled=restyled)


# ---------------------------------------------------------------------------
# Profile hub — profile photo (a portrait; no body analysis)
# ---------------------------------------------------------------------------

_PHOTO_PX = 512


class PhotoError(Exception):
    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code


def _square_jpeg(content: bytes) -> bytes:
    """The client crops to the circle; normalise to a 512px square JPEG
    (centre-cropped if it isn't square), EXIF rotation applied and metadata
    dropped."""
    from io import BytesIO

    from PIL import Image, ImageOps, UnidentifiedImageError

    try:
        img = Image.open(BytesIO(content))
        img = ImageOps.exif_transpose(img).convert("RGB")
    except (UnidentifiedImageError, OSError) as exc:
        raise PhotoError("bad_image", "That file isn't a photo we can read.") from exc
    img = ImageOps.fit(img, (_PHOTO_PX, _PHOTO_PX), Image.LANCZOS)
    out = BytesIO()
    img.save(out, "JPEG", quality=88)
    return out.getvalue()


def set_photo(
    db: Session, *, user: User, storage: ImageStorageProvider, content: bytes
) -> str:
    """Profile → photo: store the portrait and point the profile at it; the
    previous one is deleted. Only stored — never analysed."""
    url = storage.upload(
        content=_square_jpeg(content), content_type="image/jpeg", key_hint=f"avatars/{user.id}"
    )
    profile = user.profile
    if profile is None:
        profile = Profile(user_id=user.id)
        db.add(profile)
    old = profile.avatar_url
    profile.avatar_url = url
    db.commit()
    if old and old != url:
        try:
            storage.delete(url=old)
        except Exception as exc:  # noqa: BLE001 — a leftover file isn't worth failing over
            _log.warning("profile.photo.old_not_deleted", error=str(exc))
    _log.info("profile.photo.set", user_id=str(user.id))
    return url


def remove_photo(db: Session, *, user: User, storage: ImageStorageProvider) -> None:
    profile = user.profile
    if profile is None or not profile.avatar_url:
        return
    old = profile.avatar_url
    profile.avatar_url = None
    db.commit()
    try:
        storage.delete(url=old)
    except Exception as exc:  # noqa: BLE001
        _log.warning("profile.photo.not_deleted", error=str(exc))
    _log.info("profile.photo.removed", user_id=str(user.id))
