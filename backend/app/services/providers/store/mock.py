"""Dev/test store: tokens are `mock:<user_id>:<product_id>:<days>[:trial]`
(negative days = expired), so the whole purchase → entitlement path runs
without a store. Notifications reuse the same token format."""
from __future__ import annotations

from datetime import datetime, timedelta, timezone
from typing import Optional
from uuid import UUID

from app.services.providers.store.base import (
    Platform,
    StoreBillingError,
    StoreBillingProvider,
    StoreTransaction,
)


def _parse(platform: Platform, token: str) -> StoreTransaction:
    parts = token.split(":")
    if len(parts) < 4 or parts[0] != "mock":
        raise StoreBillingError("invalid_purchase", "Not a mock purchase token.")
    _, user_id, product_id, days, *rest = parts
    expires = datetime.now(timezone.utc) + timedelta(days=int(days))
    return StoreTransaction(
        platform=platform,
        store_id=f"{platform}:{user_id}:{product_id}",
        product_id=product_id,
        user_id=UUID(user_id),
        status="active" if int(days) > 0 else "expired",
        expires_at=expires,
        in_trial="trial" in rest,
        auto_renew=int(days) > 0,
        environment="sandbox",
    )


class MockStoreBillingProvider(StoreBillingProvider):
    async def verify(self, *, platform: Platform, product_id: str, token: str) -> StoreTransaction:
        tx = _parse(platform, token)
        if tx.product_id != product_id:
            raise StoreBillingError("invalid_purchase", "Product doesn't match the purchase.")
        return tx

    async def apple_notification(self, signed_payload: str) -> Optional[StoreTransaction]:
        return _parse("apple", signed_payload)

    async def google_notification(self, message: dict) -> Optional[StoreTransaction]:
        token = (message.get("subscriptionNotification") or {}).get("purchaseToken")
        return _parse("google", token) if token else None
