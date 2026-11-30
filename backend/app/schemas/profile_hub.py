"""GET /profile/hub — everything the Profile tab shows, in one response."""
from __future__ import annotations

from datetime import datetime
from typing import Literal

from pydantic import BaseModel

from app.schemas.profile import StyleProfileView
from app.schemas.settings import SettingsResponse

PlanSource = Literal["app_store", "google_play", "stripe", "invite"]


class HubAccount(BaseModel):
    display_name: str
    email: str
    auth_method: Literal["email", "apple", "google"]
    avatar_url: str | None = None
    member_since: datetime


class HubPlan(BaseModel):
    is_pro: bool
    source: PlanSource | None = None
    pro_until: datetime | None = None


class HubReferral(BaseModel):
    activated: int
    in_cycle: int
    goal: int


class ProfileHubResponse(BaseModel):
    account: HubAccount
    plan: HubPlan
    percent_complete: int  # 0-100
    next_nudge: str | None = None  # "Add your sizes to improve fit suggestions"
    style: StyleProfileView
    measurements_added: int  # 0-8
    # Height, shoulders, chest, waist and hips are all saved.
    measurements_complete: bool = False
    # §5.5.1 consent: the derived fit summary may steer outfits and the
    # stylist (never the numbers).
    use_measurements_for_fit: bool = False
    settings: SettingsResponse
    referral: HubReferral
