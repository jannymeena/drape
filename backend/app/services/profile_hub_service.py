"""The profile hub in one call: who the user is, their plan, how complete
their style profile is (and the next thing worth adding), every About You /
Your Style answer, measurements progress, settings and Invite & Earn
progress."""
from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timezone
from typing import Optional

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.db.models import StoreSubscription, User
from app.services import (
    entitlement_service,
    measurements_service,
    referral_service,
    settings_service,
)
from app.services.providers.crypto.base import Encryptor

# What a complete style profile has, in the order the hub nudges for them,
# with the nudge. Measurements count once height, chest, waist and hips are in.
_COMPLETENESS: tuple[tuple[str, str], ...] = (
    ("shopping_style", "Tell us who you shop for"),
    ("body_shape", "Add your body shape so cuts flatter you"),
    ("measurements", "Add your measurements for the best fit"),
    ("sizes", "Add your sizes to improve fit suggestions"),
    ("skin", "Add your skin tone for better colour matches"),
    ("style_aesthetics", "Pick the styles you love"),
    ("color_palettes", "Pick the colours you wear most"),
    ("fit", "Tell us how you like clothes to fit"),
    ("accessories", "Tell us how you wear accessories"),
    ("budget", "Set your budget for better shopping picks"),
    ("work", "Add your work and dress code"),
    ("style_goals", "Choose your style goals"),
    ("age_range", "Add your age range"),
)


@dataclass(frozen=True)
class Plan:
    is_pro: bool
    # Where Pro comes from: app_store | google_play | stripe | invite; None on Free.
    source: Optional[str]
    pro_until: Optional[datetime]


def _plan(db: Session, user: User) -> Plan:
    now = datetime.now(timezone.utc)
    store = db.scalars(
        select(StoreSubscription)
        .where(StoreSubscription.user_id == user.id, StoreSubscription.status.in_(("active", "grace")))
        .order_by(StoreSubscription.expires_at.desc().nulls_last())
        .limit(1)
    ).first()
    if store is not None:
        source = "app_store" if store.platform == "apple" else "google_play"
        return Plan(True, source, store.expires_at)
    if (user.subscription_tier or "free") == "pro":
        return Plan(True, "stripe", None)
    if entitlement_service.is_pro(user, now=now):
        return Plan(True, "invite", user.pro_granted_until)
    return Plan(False, None, None)


# The measurements the profile asks for first (the rest are optional).
_CORE_MEASUREMENTS = measurements_service.REQUIRED_FIELDS


def _measurements(db: Session, encryptor: Encryptor, user: User) -> tuple[int, bool]:
    """(how many of the eight are saved, whether the required ones are).
    Best-effort: unreadable measurements read as none."""
    try:
        m = measurements_service.get_for_user(db, encryptor=encryptor, user=user)
    except measurements_service.MeasurementsError:
        return 0, False
    if m is None:
        return 0, False
    fields = (
        "height_cm", "weight_kg", "shoulders_cm", "chest_cm",
        "waist_cm", "inseam_cm", "thigh_cm", "hips_cm",
    )
    added = sum(1 for f in fields if getattr(m, f, None) is not None)
    return added, all(getattr(m, f, None) is not None for f in _CORE_MEASUREMENTS)


def _answered(user: User, measurements_done: bool) -> dict[str, bool]:
    sp = user.style_profile or {}
    sizes = sp.get("sizes") or {}
    return {
        "shopping_style": bool(user.shopping_style),
        "age_range": bool(user.age_range),
        "body_shape": bool(sp.get("body_shape")),
        "measurements": measurements_done,
        "sizes": any(sizes.values()),
        "skin": bool(sp.get("skin_shade") and sp.get("undertone")),
        "style_aesthetics": bool(sp.get("style_aesthetics")),
        "color_palettes": bool(sp.get("color_palettes")),
        "fit": bool(sp.get("fit_tops") and sp.get("fit_bottoms")),
        "accessories": bool(sp.get("accessories")),
        "budget": bool(sp.get("budget_band") or sp.get("brand_tier")),
        "work": bool(sp.get("occupations")),
        "style_goals": bool(user.style_goals),
    }


def completeness(user: User, measurements_done: bool) -> tuple[int, Optional[str]]:
    """(percent complete, the next nudge — None when complete)."""
    answered = _answered(user, measurements_done)
    done = sum(answered[key] for key, _ in _COMPLETENESS)
    nudge = next((hint for key, hint in _COMPLETENESS if not answered[key]), None)
    return round(done * 100 / len(_COMPLETENESS)), nudge


@dataclass(frozen=True)
class Hub:
    user: User
    plan: Plan
    percent_complete: int
    next_nudge: Optional[str]
    measurements_added: int
    measurements_complete: bool
    settings: object
    referral: referral_service.Progress


def hub(db: Session, *, encryptor: Encryptor, user: User) -> Hub:
    added, core_done = _measurements(db, encryptor, user)
    percent, nudge = completeness(user, core_done)
    return Hub(
        user=user,
        plan=_plan(db, user),
        percent_complete=percent,
        next_nudge=nudge,
        measurements_added=added,
        measurements_complete=core_done,
        settings=settings_service.get_or_create(db, user=user),
        referral=referral_service.progress(db, user=user),
    )

