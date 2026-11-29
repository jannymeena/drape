"""In-app purchases — verify / restore from the app, the stores'
notifications, and the plans the Pro screens show. Prices are never sent
from here: the app shows the store's own (localized) prices."""
from __future__ import annotations

import base64
import json
import secrets

from fastapi import APIRouter, Depends, HTTPException, Request, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.api.dependencies.auth import get_current_user
from app.api.dependencies.providers import get_store_billing_provider
from app.core.config import settings
from app.db.models import StoreSubscription, User
from app.db.session import get_db
from app.schemas.iap import (
    PlanLimit,
    PlansResponse,
    RestoreRequest,
    StoreSubscriptionResponse,
    VerifyPurchaseRequest,
)
from app.services import entitlement_service, store_billing_service, usage_service, wardrobe_service
from app.services.providers.store.base import StoreBillingError, StoreBillingProvider

router = APIRouter(prefix="/billing", tags=["billing"])


def _store(store: StoreBillingProvider | None = Depends(get_store_billing_provider)) -> StoreBillingProvider:
    if store is None:
        raise HTTPException(
            status_code=400,
            detail={"code": "iap_unavailable", "message": "In-app purchases aren't available yet."},
        )
    return store


def _http(e: StoreBillingError) -> HTTPException:
    code = 502 if e.code == "store_unavailable" else 400
    return HTTPException(status_code=code, detail={"code": e.code, "message": str(e)})


def _state(db: Session, user: User) -> StoreSubscriptionResponse:
    row = db.scalars(
        select(StoreSubscription)
        .where(StoreSubscription.user_id == user.id)
        .order_by(StoreSubscription.expires_at.desc().nulls_last())
        .limit(1)
    ).first()
    if row is None:
        return StoreSubscriptionResponse(is_pro=entitlement_service.is_pro(user))
    return StoreSubscriptionResponse(
        is_pro=entitlement_service.is_pro(user),
        platform=row.platform,
        product_id=row.product_id,
        status=row.status,
        expires_at=row.expires_at,
        in_trial=row.in_trial,
        auto_renew=row.auto_renew,
    )


@router.get("/plans", response_model=PlansResponse)
def plans(user: User = Depends(get_current_user)) -> PlansResponse:
    """Free vs Pro: the limits the backend enforces today."""
    return PlansResponse(
        products=list(store_billing_service.PRODUCTS),
        limits=[
            PlanLimit(key="outfits", free=usage_service.DEFAULT_OUTFIT_LIMIT, period="week"),
            PlanLimit(
                key="wardrobe_items", free=wardrobe_service.FREE_TIER_REAL_ITEM_LIMIT, period="total"
            ),
            PlanLimit(key="stylist_chats", free=usage_service.DEFAULT_ADVISOR_LIMIT, period="week"),
            PlanLimit(key="buy_dont_buy", free=usage_service.DEFAULT_BDB_LIMIT, period="week"),
            PlanLimit(key="mix_and_match", free=usage_service.DEFAULT_MIX_LIMIT, period="week"),
        ],
    )


@router.get("/iap/subscription", response_model=StoreSubscriptionResponse)
def subscription(
    db: Session = Depends(get_db), user: User = Depends(get_current_user)
) -> StoreSubscriptionResponse:
    return _state(db, user)


@router.post("/iap/verify", response_model=StoreSubscriptionResponse)
async def verify(
    payload: VerifyPurchaseRequest,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
    store: StoreBillingProvider = Depends(_store),
) -> StoreSubscriptionResponse:
    try:
        await store_billing_service.verify_purchase(
            db, user=user, store=store, platform=payload.platform,
            product_id=payload.product_id, token=payload.token,
        )
    except StoreBillingError as e:
        raise _http(e)
    return _state(db, user)


@router.post("/iap/restore", response_model=StoreSubscriptionResponse)
async def restore(
    payload: RestoreRequest,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
    store: StoreBillingProvider = Depends(_store),
) -> StoreSubscriptionResponse:
    """Restore Purchases: re-verify what the store says this device owns.
    Purchases that don't verify (or belong to another account) are skipped."""
    for p in payload.purchases:
        try:
            await store_billing_service.verify_purchase(
                db, user=user, store=store, platform=payload.platform,
                product_id=p.product_id, token=p.token,
            )
        except StoreBillingError as e:
            if e.code == "store_unavailable":
                raise _http(e)
    return _state(db, user)


@router.post("/webhook/apple", status_code=status.HTTP_204_NO_CONTENT)
async def apple_webhook(
    request: Request,
    db: Session = Depends(get_db),
    store: StoreBillingProvider = Depends(_store),
) -> None:
    """App Store Server Notifications v2 (the signed payload is the proof)."""
    body = await request.json()
    try:
        tx = await store.apple_notification(body.get("signedPayload", ""))
    except StoreBillingError as e:
        raise _http(e)
    await store_billing_service.apply_notification(db, tx=tx)


@router.post("/webhook/google", status_code=status.HTTP_204_NO_CONTENT)
async def google_webhook(
    request: Request,
    token: str = "",
    db: Session = Depends(get_db),
    store: StoreBillingProvider = Depends(_store),
) -> None:
    """Google RTDN via a Pub/Sub push subscription whose URL carries
    `?token=GOOGLE_RTDN_TOKEN`."""
    expected = settings.google_rtdn_token or ""
    if not expected or not secrets.compare_digest(token, expected):
        raise HTTPException(status_code=403, detail={"code": "forbidden", "message": "Bad token."})
    body = await request.json()
    try:
        message = json.loads(base64.b64decode((body.get("message") or {}).get("data") or "e30="))
        tx = await store.google_notification(message)
    except StoreBillingError as e:
        raise _http(e)
    except ValueError:
        raise HTTPException(status_code=400, detail={"code": "bad_message", "message": "Bad message."})
    await store_billing_service.apply_notification(db, tx=tx)
