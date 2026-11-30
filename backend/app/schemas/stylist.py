"""The Stylist tab: chat, Buy or Skip, Gap Analyzer, home."""
from __future__ import annotations

from datetime import datetime
from typing import Literal
from uuid import UUID

from pydantic import BaseModel, Field, HttpUrl

from app.schemas.outfit import LogOutfitToast, WeatherAttributionResponse, WeatherContext
from app.schemas.usage import UsageCounters

# ─── Chat ────────────────────────────────────────────────────────────────────


class AdvisorSuggestion(BaseModel):
    """Legacy (pre-looks) category suggestion — still read from old saved
    conversations, never written."""

    name: str
    category: str
    reason: str
    product_id: UUID | None = None


class AdvisorLookItem(BaseModel):
    """A real catalog product in a look, snapshotted when the answer was given
    so old conversations stay readable if the product later leaves the feed."""

    product_id: UUID
    name: str
    brand: str
    category: str
    price_cents: int
    currency: str
    image_url: str
    product_url: str
    retailer: str


class AdvisorLook(BaseModel):
    """Pieces to buy."""

    name: str
    # One line tying the look to the user's own wardrobe or profile.
    note: str = ""
    items: list[AdvisorLookItem]
    total_price_cents: int


class ChatOutfitItem(BaseModel):
    """One of the user's own pieces in a chat outfit (snapshot)."""

    item_id: UUID
    name: str
    category: str
    subcategory: str | None = None
    image_url: str | None = None


class ChatOutfit(BaseModel):
    """An outfit from the user's own wardrobe. `outfit_id` is set once they
    wear or save it (it's then a real outfit)."""

    name: str
    tag: str | None = None  # "Dinner casual"
    occasion: str = "other"
    note: str = ""
    items: list[ChatOutfitItem]
    outfit_id: UUID | None = None
    saved: bool = False
    worn: bool = False


class AdvisorMessage(BaseModel):
    role: Literal["user", "assistant"]
    content: str
    photo: bool = False  # the user attached a photo (not kept)
    outfits: list[ChatOutfit] | None = None
    looks: list[AdvisorLook] | None = None
    follow_ups: list[str] | None = None
    weather: WeatherContext | None = None
    feedback: Literal["up", "down"] | None = None
    suggestions: list[AdvisorSuggestion] | None = None


class AdvisorConversationResponse(BaseModel):
    id: UUID
    title: str
    messages: list[AdvisorMessage]
    updated_at: datetime
    # Chats left this week (after this turn, on an ask).
    usage: UsageCounters | None = None
    # Shown under a weather line when an answer used the weather.
    weather_attribution: WeatherAttributionResponse | None = None


class AdvisorHistoryResponse(BaseModel):
    conversations: list[AdvisorConversationResponse]


class FeedbackRequest(BaseModel):
    value: Literal["up", "down"] | None


class ChatOutfitSaveResponse(BaseModel):
    outfit_id: UUID
    saved: bool


class ChatOutfitWearResponse(BaseModel):
    outfit_id: UUID
    current_streak: int
    toast: LogOutfitToast


# ─── Buy or Skip ─────────────────────────────────────────────────────────────


class BuyDontBuyResponse(BaseModel):
    id: UUID
    product_name: str | None
    verdict: Literal["buy", "dont_buy"]
    score: int
    fit_reason: str
    value_reason: str
    gap_reason: str
    created_at: datetime
    source: Literal["photo", "link"] = "photo"
    source_url: str | None = None
    image_url: str | None = None
    price_cents: int | None = None
    currency: str | None = None
    retailer: str | None = None


class BuyDontBuyHistoryResponse(BaseModel):
    checks: list[BuyDontBuyResponse]
    usage: UsageCounters | None = None


class BuyCheckLinkRequest(BaseModel):
    url: HttpUrl = Field(description="A product page (http/https)")


# ─── Gap Analyzer ────────────────────────────────────────────────────────────


class GapSample(BaseModel):
    label: str
    image_url: str | None = None


class AnalyzerGap(BaseModel):
    category: str
    label: str  # "Outerwear"
    title: str  # "A neutral tailored outer layer"
    reason: str
    priority: Literal["high", "medium"]
    have: int
    recommended: int
    outfits_unlocked: int
    image_url: str | None = None


class PlentyOf(BaseModel):
    label: str
    count: int


class GapAnalyzerResponse(BaseModel):
    ready: bool  # false below `min_items` of the user's own pieces
    item_count: int
    min_items: int
    # Not ready: what's short, and a few of their pieces to show.
    needed_hint: str | None = None
    samples: list[GapSample] = Field(default_factory=list)
    # Ready:
    score: int | None = None
    score_after: int | None = None
    key_pieces: int = 0
    gaps: list[AnalyzerGap] = Field(default_factory=list)
    hidden_gaps: int = 0  # free tier sees the top gap
    plenty: list[PlentyOf] = Field(default_factory=list)


# ─── Home ────────────────────────────────────────────────────────────────────


class StylistPrompt(BaseModel):
    kind: Literal["occasion", "outfits", "gaps", "buy"]
    text: str


class StylistTip(BaseModel):
    title: str
    body: str


class StylistHomeResponse(BaseModel):
    first_name: str | None
    wardrobe_count: int
    has_measurements: bool
    palette: str | None
    prompts: list[StylistPrompt]
    tip: StylistTip
    chats: UsageCounters
    buy_checks: UsageCounters
    is_pro: bool
