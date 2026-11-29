"""Pro bought in the app (App Store / Google Play): verified purchases and
restores from the app, and the stores' notifications, kept as
`store_subscriptions` rows; `users.subscription_tier` follows them.

A user is Pro while any of their store subscriptions is active (or in a
billing grace period) — or their Stripe subscription is (billing_service);
neither path drops the other's Pro. Invite & Earn grants sit on top
(entitlement_service)."""
from __future__ import annotations

from datetime import datetime, timezone
from typing import Optional

import structlog
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.db.models import StoreSubscription, Subscription, User
from app.services.providers.store.base import (
    Platform,
    StoreBillingError,
    StoreBillingProvider,
    StoreTransaction,
)

_log = structlog.get_logger("store_billing")

# The products the app sells (same ids in App Store Connect and Play Console).
PRODUCTS = {"zoura_pro_monthly": "monthly", "zoura_pro_annual": "annual"}


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _upsert(db: Session, *, user_id, tx: StoreTransaction) -> StoreSubscription:
    row = db.scalar(
        select(StoreSubscription).where(
            StoreSubscription.platform == tx.platform, StoreSubscription.store_id == tx.store_id
        )
    )
    if row is None:
        row = StoreSubscription(platform=tx.platform, store_id=tx.store_id, user_id=user_id)
        db.add(row)
    row.product_id = tx.product_id
    row.status = tx.status
    row.expires_at = tx.expires_at
    row.in_trial = tx.in_trial
    row.auto_renew = tx.auto_renew
    row.environment = tx.environment
    return row


def _store_active(db: Session, user: User) -> bool:
    now = _now()
    rows = db.scalars(
        select(StoreSubscription).where(
            StoreSubscription.user_id == user.id,
            StoreSubscription.status.in_(("active", "grace")),
        )
    ).all()
    return any(r.status == "grace" or r.expires_at is None or r.expires_at > now for r in rows)


def _stripe_active(db: Session, user: User) -> bool:
    sub = db.scalar(select(Subscription).where(Subscription.user_id == user.id))
    return sub is not None and sub.status == "active" and sub.current_period_end > _now()


def sync_tier(db: Session, *, user: User) -> None:
    """Pro while a store or Stripe subscription is live. The caller commits."""
    pro = _store_active(db, user) or _stripe_active(db, user)
    tier = "pro" if pro else "free"
    if user.subscription_tier != tier:
        _log.info("store_billing.tier", user_id=str(user.id), tier=tier)
    user.subscription_tier = tier


async def verify_purchase(
    db: Session,
    *,
    user: User,
    store: StoreBillingProvider,
    platform: Platform,
    product_id: str,
    token: str,
) -> StoreSubscription:
    """A purchase (or restore) the app just made: verify it with the store
    and make the user Pro while it's live."""
    if product_id not in PRODUCTS:
        raise StoreBillingError("invalid_purchase", "Unknown product.")
    tx = await store.verify(platform=platform, product_id=product_id, token=token)
    if tx.user_id is not None and tx.user_id != user.id:
        raise StoreBillingError("invalid_purchase", "This purchase belongs to another account.")
    existing = db.scalar(
        select(StoreSubscription).where(
            StoreSubscription.platform == tx.platform, StoreSubscription.store_id == tx.store_id
        )
    )
    if existing is not None and existing.user_id != user.id:
        raise StoreBillingError("invalid_purchase", "This purchase belongs to another account.")
    row = _upsert(db, user_id=user.id, tx=tx)
    db.flush()
    sync_tier(db, user=user)
    db.commit()
    _log.info(
        "store_billing.verified",
        user_id=str(user.id),
        platform=platform,
        product_id=product_id,
        status=tx.status,
    )
    return row


async def apply_notification(db: Session, *, tx: Optional[StoreTransaction]) -> None:
    """A store notification: update the subscription and its user's tier.
    Unknown subscriptions with no user to tie them to are logged and
    dropped (the app's verify call creates them)."""
    if tx is None:
        return
    row = db.scalar(
        select(StoreSubscription).where(
            StoreSubscription.platform == tx.platform, StoreSubscription.store_id == tx.store_id
        )
    )
    user_id = row.user_id if row is not None else tx.user_id
    user = db.get(User, user_id) if user_id else None
    if user is None:
        _log.warning("store_billing.notification_unmatched", platform=tx.platform)
        return
    _upsert(db, user_id=user.id, tx=tx)
    db.flush()
    sync_tier(db, user=user)
    db.commit()
    _log.info("store_billing.notified", user_id=str(user.id), status=tx.status)
