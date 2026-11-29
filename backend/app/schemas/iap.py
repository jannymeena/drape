"""In-app purchases (App Store / Google Play) and the plans the app shows."""
from __future__ import annotations

from datetime import datetime
from typing import Literal

from pydantic import BaseModel, Field

StorePlatform = Literal["apple", "google"]


class StorePurchase(BaseModel):
    product_id: str = Field(max_length=100)
    # Apple: the transaction's signed JWS; Google: the purchase token.
    token: str = Field(max_length=20_000)


class VerifyPurchaseRequest(StorePurchase):
    platform: StorePlatform


class RestoreRequest(BaseModel):
    platform: StorePlatform
    purchases: list[StorePurchase] = Field(max_length=20)


class StoreSubscriptionResponse(BaseModel):
    is_pro: bool
    platform: StorePlatform | None = None
    product_id: str | None = None
    status: str | None = None
    expires_at: datetime | None = None
    in_trial: bool = False
    auto_renew: bool = False


class PlanLimit(BaseModel):
    key: Literal["outfits", "wardrobe_items", "stylist_chats", "buy_dont_buy", "mix_and_match"]
    free: int  # the cap on Free
    period: Literal["week", "total"]
    pro: int | None = None  # None = unlimited


class PlansResponse(BaseModel):
    products: list[str]  # store product ids; prices come from the store
    limits: list[PlanLimit]
