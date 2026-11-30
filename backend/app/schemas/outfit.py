"""Phase 6c — outfit + today dashboard request/response shapes.

`Occasion` is any key of the occasion rulebook (`app/data/occasion_rules.yaml`);
the DB column is plain VARCHAR, so adding an occasion is a data change — no
migration.

Item references inside an outfit are stored as JSONB on the row but exposed as
typed `OutfitItem` objects on the wire — the client renders them client-side
(2x2 grid per plan.md decision #2; no server-side composites).
"""
from __future__ import annotations

from datetime import date, datetime
from typing import Annotated, Any, Literal
from datetime import date as date_type
from uuid import UUID

from pydantic import (
    AfterValidator,
    BaseModel,
    ConfigDict,
    Field,
    computed_field,
    model_validator,
)

from app.schemas.day_plan import DayPlanDayResponse
from app.data import occasion_rules
from app.services import dress_priority as _dress_priority


def _known_occasion(value: str) -> str:
    if value not in occasion_rules.rules().occasions:
        raise ValueError(
            f"unknown occasion {value!r}; one of {', '.join(occasion_rules.occasion_keys())}"
        )
    return value


Occasion = Annotated[str, AfterValidator(_known_occasion)]
GenerationMethod = Literal["anthropic_v1", "manual_mix", "stylist_chat", "logged_past"]
ToastVariant = Literal["milestone", "streak", "default"]


class OutfitItem(BaseModel):
    """Per-item snapshot baked into the outfit row. Carrying name/category/
    primary_image_url denormalized means historical outfits stay readable even
    if the underlying wardrobe_item is later edited or deleted."""

    item_id: UUID
    name: str
    category: str
    subcategory: str | None = None
    primary_image_url: str | None = None
    # The piece alone on a transparent square, for the outfit picture (box =
    # x, y, w, h on it, 0–1). Null for shop products and pieces without one.
    cutout_url: str | None = None
    cutout_box: list[float] | None = None
    color_name: str | None = None
    formality: str | None = None
    why_it_works: str | None = None
    is_starter_wardrobe: bool = False
    # Set when the piece is an AWIN product the user doesn't own (a starter
    # item or a shop fill) — the client shows a "Buy" pill linking here.
    product_id: UUID | None = None
    product_url: str | None = None
    price_cents: int | None = None
    currency: str | None = None
    retailer: str | None = None

    @computed_field  # type: ignore[prop-decorator]
    @property
    def dress_priority(self) -> int:
        """0–1000: how much of the outfit picture the piece may claim.
        Resolved on read, so a re-tuned table applies to old outfits too."""
        return _dress_priority.resolve(self.category, self.subcategory)


class WeatherContext(BaseModel):
    temp_c: float
    feels_like_c: float
    condition: str
    humidity_pct: int | None = None
    wind_kph: float | None = None


class WeatherAttributionResponse(BaseModel):
    """Attribution the provider's terms require next to its data (WeatherKit:
    the Apple Weather mark + a link to its data-sources page)."""

    service_name: str
    logo_light_url: str
    logo_dark_url: str
    legal_url: str


class OutfitResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    user_id: UUID
    occasion: Occasion
    # Today's outfits: the day plan they were styled for (Plan a day's
    # occasion key + dress level) and which of the day's looks (0-2) they are.
    day_occasion: str | None = None
    dress_level: str | None = None
    slot: int | None = None
    items: list[OutfitItem]
    image_url: str | None
    ai_reasoning_short: str | None
    ai_reasoning_full: str | None
    compatibility_score: int | None
    weather_context: WeatherContext | None
    using_starter_wardrobe: bool
    generation_method: GenerationMethod
    is_logged: bool
    logged_at: datetime | None
    worn_count: int
    is_favorite: bool = False
    # True when any piece is a product the user doesn't own: the client swaps
    # "Wear this" for "Shop the look" (logging such an outfit is refused).
    shop_the_look: bool = False
    created_at: datetime
    updated_at: datetime


class OutfitFavoriteResponse(BaseModel):
    outfit_id: UUID
    is_favorite: bool
    favorited_at: datetime | None


class GenerateOutfitsRequest(BaseModel):
    """Optional context overrides. When omitted, occasions default to
    [work, casual, date_night] (CTO doc) and the user's stored timezone /
    location drives the weather lookup."""

    occasions: list[Occasion] | None = None
    lat: float | None = None
    lon: float | None = None


class GenerateOutfitsResponse(BaseModel):
    outfits: list[OutfitResponse]
    using_starter_wardrobe: bool


class StyleTodayRequest(BaseModel):
    """Today's looks for the day's plan, styled in one call (POST
    /today/outfits). Unlike `/today/generate-outfits`, this is part of the
    free daily set and does not consume a weekly outfit credit."""

    lat: float | None = None
    lon: float | None = None


class StyleTodayResponse(BaseModel):
    """0 to 3 looks (1 in starter mode). With none, `missing_roles` names
    what the wardrobe would need for one (top, bottom, dress, outerwear,
    shoes, accessory)."""

    outfits: list[OutfitResponse]
    missing_roles: list[str] = Field(default_factory=list)


class TodayUser(BaseModel):
    name: str
    location: str | None
    timezone: str | None


class BannerDismissResponse(BaseModel):
    banner: str
    dismissed_at: datetime
    hidden_for_days: int


class TodayBanners(BaseModel):
    starter_wardrobe: bool = False
    incomplete_profile: bool = False


class TodayUsage(BaseModel):
    """Stub usage counters. Real free-tier enforcement lands in 6d; for 6c
    the dashboard reports the count of outfits generated today vs the soft
    target so the client can show progress without 4xx-blocking the user."""

    outfits_generated_today: int
    outfit_target_per_day: int = 3
    resets_at: datetime | None = None


class OccasionOption(BaseModel):
    """An occasion the app can style, in display order. `daily` ones are
    filled on Today every day; the rest are styled on demand."""

    key: str
    label: str
    daily: bool


class TodayDashboardResponse(BaseModel):
    user: TodayUser
    # Always the current conditions (cached ~15 min per ~1 km area), not the
    # snapshot an outfit was styled for — that stays on each outfit.
    weather: WeatherContext | None
    weather_attribution: WeatherAttributionResponse | None = None
    outfits: list[OutfitResponse]
    usage: TodayUsage
    banners: TodayBanners
    # The dashboard is read-only: it doesn't generate outfits inline. Outfits
    # are styled for today's plan:
    # * `wardrobe_mode` — `starter`: from the starter wardrobe only, one look;
    #   `wardrobe`: from the user's own pieces only, up to three.
    # * `needs_plan` — today isn't planned: the client asks the user to pick
    #   what's on (Plan a day) instead of showing outfits.
    # * `needs_styling` — the plan's looks aren't styled yet: the client
    #   shows a skeleton and asks for them via POST /today/outfits (one call).
    # * `wardrobe_ready` — False: nothing suitable for the plan ('add items'
    #   empty state); `missing_roles` names what would complete a look.
    wardrobe_mode: Literal["starter", "wardrobe"] = "wardrobe"
    wardrobe_ready: bool = False
    needs_plan: bool = False
    needs_styling: bool = False
    missing_roles: list[str] = Field(default_factory=list)
    # Every occasion the rulebook defines — the app's occasion chips.
    occasions: list[OccasionOption] = Field(default_factory=list)
    # Today's and tomorrow's plans (Plan a day), so the frame can show the
    # plan pill without a second call. The week comes from GET /today/plans.
    day_plans: list[DayPlanDayResponse] = Field(default_factory=list)


class ReasoningItem(BaseModel):
    item_id: UUID
    name: str
    why_it_works: str | None
    image_url: str | None = None
    # For the client's coloured category-silhouette placeholder when the item
    # has no photo.
    category: str | None = None
    color_name: str | None = None


class OutfitReasoningResponse(BaseModel):
    outfit_id: UUID
    full_text: str | None
    items: list[ReasoningItem]
    compatibility_score: int | None
    compatibility_label: str
    factors: list[str]


class MixSwap(BaseModel):
    """One change to the look: swap (both ids), add a piece to an empty
    slot (no old id) or remove one (no new id)."""

    old_item_id: UUID | None = None
    new_item_id: UUID | None = None

    @model_validator(mode="after")
    def _one_side(self) -> "MixSwap":
        if self.old_item_id is None and self.new_item_id is None:
            raise ValueError("A change needs an old or a new item id.")
        return self


ChangeReason = Literal[
    "too_formal",
    "too_casual",
    "too_warm",
    "too_cold",
    "not_my_colours",
    "wore_recently",
    "not_my_style",
    "other",
]


class RegenerateRequest(BaseModel):
    """Change it's "Update this outfit". All optional: an empty body is a
    plain regenerate."""

    reasons: list[ChangeReason] = Field(default_factory=list, max_length=3)
    note: str | None = Field(default=None, max_length=140)  # the "Other" text
    keep_item_ids: list[UUID] = Field(default_factory=list, max_length=6)
    not_for_me: bool = False


class MixAndMatchRequest(BaseModel):
    swapped_items: list[MixSwap] = Field(min_length=1)


class MixAndMatchResponse(BaseModel):
    outfit_id: UUID
    items: list[OutfitItem]
    compatibility_score: int
    image_url: str | None


class LogOutfitToast(BaseModel):
    type: ToastVariant
    message: str
    duration_ms: int
    background: str
    haptic: str


class LogOutfitResponse(BaseModel):
    outfit_id: UUID
    logged_at: datetime
    current_streak: int
    longest_streak: int
    total_outfits_logged: int
    toast: LogOutfitToast


HistoryFilter = Literal["this_week", "this_month", "last_3_months", "all"]


class HistoryStreak(BaseModel):
    days: int
    started_at: date | None
    is_active: bool


class HistoryEntry(BaseModel):
    outfit_id: UUID
    logged_at: datetime
    occasion: Occasion
    items_count: int
    worn_count: int
    image_url: str | None
    items: list[OutfitItem]


class FavouriteOutfitsResponse(BaseModel):
    """Every hearted outfit, the most recently hearted first."""

    outfits: list[OutfitResponse]


class LogPastOutfitRequest(BaseModel):
    """History's "Add what you wore": the pieces worn on a past day."""

    date: date_type
    item_ids: list[UUID] = Field(min_length=2, max_length=6)


class OutfitHistoryResponse(BaseModel):
    outfits: list[HistoryEntry]
    total_count: int
    current_streak: HistoryStreak
    filter: HistoryFilter


class StructuredOutfitProposal(BaseModel):
    """Schema we ask Claude to fill via structured output. Used internally in
    outfit_service to validate the LLM's reply before persisting."""

    model_config = ConfigDict(extra="ignore")

    occasion: Occasion
    item_ids: list[UUID] = Field(min_length=2, max_length=8)
    reasoning_short: str = Field(min_length=1, max_length=500)
    reasoning_full: str = Field(min_length=1, max_length=4000)
    per_item_rationales: dict[str, str] = Field(default_factory=dict)
    compatibility_score: int = Field(ge=0, le=100)
    factors: list[str] = Field(default_factory=list)


class GeneratedOutfitDraft(BaseModel):
    """Internal — what outfit_service.generate_one returns before persistence.
    Lets the dashboard reuse the same generation path for force-generate."""

    occasion: Occasion
    items: list[OutfitItem]
    weather_context: WeatherContext | None
    using_starter_wardrobe: bool
    proposal: StructuredOutfitProposal
    generation_method: GenerationMethod


# A loose payload shape for the items-JSONB column; exposed so the service can
# persist and the route can read with one canonical conversion.
def outfit_items_to_payload(items: list[OutfitItem]) -> list[dict[str, Any]]:
    return [item.model_dump(mode="json") for item in items]


def payload_to_outfit_items(payload: list[dict[str, Any]] | None) -> list[OutfitItem]:
    if not payload:
        return []
    return [OutfitItem.model_validate(p) for p in payload]
