"""Shop wire shapes (items 7a-7e)."""
from __future__ import annotations

from datetime import datetime
from typing import Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field


class ProductResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    name: str
    brand: str
    category: str
    price_cents: int
    currency: str
    image_url: str
    product_url: str
    retailer: str


class BrowseProduct(ProductResponse):
    """A Shop card: the product, its sizes and sale price, and how well it
    suits the user (match 0-100 and one reason; null with personalization
    off)."""

    color_name: str | None = None
    sizes: list[str] = Field(default_factory=list)
    original_price_cents: int | None = None
    match: int | None = None
    reason: str | None = None
    wishlisted: bool = False


class BrowseGap(BaseModel):
    category: str
    phrase: str  # "a neutral tailored outer layer"
    pairs_with: int  # the user's own pieces it would go with


class ShopBrowseResponse(BaseModel):
    """GET /shop/browse. The sections (gap, for_you, deals, popular, facets)
    come with the first page only."""

    results: list[BrowseProduct]
    total: int
    filters_active: int
    gap: BrowseGap | None = None
    for_you: list[BrowseProduct] = Field(default_factory=list)
    deals: list[BrowseProduct] = Field(default_factory=list)
    # "Popular in your palette" — only when nothing matches the filters.
    popular: list[BrowseProduct] = Field(default_factory=list)
    colour_facets: list[str] = Field(default_factory=list)
    # The user's sizes by category, for "Use my sizes".
    my_sizes: dict[str, str] = Field(default_factory=dict)


class BrowseCountResponse(BaseModel):
    count: int


class TodayShopResponse(BaseModel):
    """Today's "Shop the look" (GET /today/shop): up to 3 products and why.

    `kind`: look (starter outfit's pieces) | missing (what today's plan needs)
    | gap (wardrobe gaps) | rain | sun | cold | heat (today's weather) |
    occasion (accessories for today's occasion) | picks (anything).
    `title` is the heading for it, e.g. "For today's rain"."""

    kind: Literal[
        "look", "missing", "gap", "rain", "sun", "cold", "heat", "occasion", "picks"
    ]
    title: str
    products: list[ProductResponse]


class ShopFeedResponse(BaseModel):
    products: list[ProductResponse]
    measurements_complete: bool


class AdvisorAskRequest(BaseModel):
    question: str = Field(min_length=1, max_length=500)
    conversation_id: UUID | None = None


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
    name: str
    # One line tying the look to the user's own wardrobe or profile.
    note: str = ""
    items: list[AdvisorLookItem]
    total_price_cents: int


class AdvisorMessage(BaseModel):
    role: Literal["user", "assistant"]
    content: str
    looks: list[AdvisorLook] | None = None
    suggestions: list[AdvisorSuggestion] | None = None


class AdvisorConversationResponse(BaseModel):
    id: UUID
    title: str
    messages: list[AdvisorMessage]
    updated_at: datetime


class AdvisorHistoryResponse(BaseModel):
    conversations: list[AdvisorConversationResponse]


class BuyDontBuyResponse(BaseModel):
    id: UUID
    product_name: str | None
    verdict: Literal["buy", "dont_buy"]
    score: int
    fit_reason: str
    value_reason: str
    gap_reason: str
    created_at: datetime


class BuyDontBuyHistoryResponse(BaseModel):
    checks: list[BuyDontBuyResponse]


class GapItem(BaseModel):
    category: str
    have: int
    recommended: int
    reason: str
    outfits_unlocked: int


class GapAnalysisResponse(BaseModel):
    gaps: list[GapItem]
    is_teaser: bool  # free tier sees only the top gap
    pro_teaser: str | None = None


class WishlistAddRequest(BaseModel):
    product_id: UUID


class WishlistEntry(BaseModel):
    product: ProductResponse
    added_price_cents: int
    current_price_cents: int | None
    price_drop_cents: int  # 0 when no drop
    added_at: datetime


class WishlistResponse(BaseModel):
    items: list[WishlistEntry]
