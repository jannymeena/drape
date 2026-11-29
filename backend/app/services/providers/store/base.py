"""StoreBillingProvider — Pro bought in the app, through the App Store or
Google Play (same provider pattern as payment/ai/push).

The provider only *verifies*: it turns what the app sends after a purchase
(Apple's signed transaction, Google's purchase token) and what the stores
send later (App Store Server Notifications v2, Google RTDN) into a
`StoreTransaction`. `store_billing_service` owns what that means for the
user (the `store_subscriptions` row and `users.subscription_tier`)."""
from __future__ import annotations

from abc import ABC, abstractmethod
from dataclasses import dataclass
from datetime import datetime
from typing import Literal, Optional
from uuid import UUID

Platform = Literal["apple", "google"]


class StoreBillingError(Exception):
    """code: 'invalid_purchase' (the store says no / the proof doesn't
    verify — 400) or 'store_unavailable' (the store couldn't be reached —
    502)."""

    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code


@dataclass(frozen=True)
class StoreTransaction:
    platform: Platform
    # Apple originalTransactionId / Google purchase token: one subscription,
    # stable across renewals.
    store_id: str
    product_id: str
    # The user the app tied the purchase to (Apple appAccountToken / Google
    # obfuscatedExternalAccountId) — None when the store doesn't say.
    user_id: Optional[UUID]
    status: Literal["active", "grace", "expired", "revoked"]
    expires_at: Optional[datetime]
    in_trial: bool
    auto_renew: bool
    environment: str  # production | sandbox


class StoreBillingProvider(ABC):
    @abstractmethod
    async def verify(self, *, platform: Platform, product_id: str, token: str) -> StoreTransaction:
        """A purchase or restore from the app: Apple's signed transaction JWS,
        or Google's purchase token."""

    @abstractmethod
    async def apple_notification(self, signed_payload: str) -> Optional[StoreTransaction]:
        """App Store Server Notification v2 → the subscription's new state
        (None for notification types that don't change it)."""

    @abstractmethod
    async def google_notification(self, message: dict) -> Optional[StoreTransaction]:
        """Google RTDN (the decoded Pub/Sub `message.data`) → the
        subscription's new state (None for test / non-subscription ones)."""
