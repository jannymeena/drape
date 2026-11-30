"""Shop routes (2.4 — items 7a-7e)."""
from __future__ import annotations

import hashlib
from uuid import UUID

from fastapi import (
    APIRouter,
    Depends,
    File,
    Form,
    HTTPException,
    Query,
    Request,
    Response,
    UploadFile,
    status,
)
from sqlalchemy.orm import Session

from app.api.dependencies.auth import get_current_user
from app.api.dependencies.billing import _is_pro
from app.api.dependencies.providers import get_affiliate_provider, get_ai_provider
from app.db.models import AdvisorConversation, BuyDontBuyResult, User
from app.db.session import get_db
from app.schemas.shop import (
    AdvisorAskRequest,
    AdvisorConversationResponse,
    AdvisorHistoryResponse,
    AdvisorMessage,
    BrowseCountResponse,
    BrowseGap,
    BrowseProduct,
    BuyDontBuyHistoryResponse,
    BuyDontBuyResponse,
    GapAnalysisResponse,
    GapItem,
    ProductResponse,
    ShopBrowseResponse,
    ShopFeedResponse,
    WishlistAddRequest,
    WishlistEntry,
    WishlistResponse,
)
from app.services import shop_browse_service, shop_service
from app.services.billing_service import PLAN_SUMMARY
from app.services.providers.affiliate.base import AffiliateProvider
from app.services.providers.ai.base import AIProvider
from app.services.shop_service import ShopError
from app.services.usage_service import UsageError

router = APIRouter(prefix="/shop", tags=["shop"])

# Same validation limits as the wardrobe scanner.
_ALLOWED_IMAGE_TYPES = {"image/jpeg", "image/png", "image/webp"}
_MAX_IMAGE_BYTES = 10 * 1024 * 1024


def _translate_usage(err: UsageError) -> HTTPException:
    return HTTPException(
        status_code=status.HTTP_429_TOO_MANY_REQUESTS,
        detail={
            "error": err.code,
            "resource": err.resource,
            "used": err.used,
            "limit": err.limit,
            "resets_at": err.resets_at.isoformat() if err.resets_at else None,
            "message": str(err),
            "plans": PLAN_SUMMARY,
        },
    )


def _to_conversation(convo: AdvisorConversation) -> AdvisorConversationResponse:
    return AdvisorConversationResponse(
        id=convo.id,
        title=convo.title,
        messages=[AdvisorMessage(**m) for m in convo.messages],
        updated_at=convo.updated_at,
    )


def _to_bdb(row: BuyDontBuyResult) -> BuyDontBuyResponse:
    return BuyDontBuyResponse(
        id=row.id,
        product_name=row.product_name,
        verdict=row.verdict,
        score=row.score,
        fit_reason=row.reasons.get("fit", ""),
        value_reason=row.reasons.get("value", ""),
        gap_reason=row.reasons.get("gap", ""),
        created_at=row.created_at,
    )


@router.get("/feed", response_model=ShopFeedResponse)
def feed(
    request: Request,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> Response:
    """Cache-validated: the ETag is the response body's hash, so a client
    sending it back in If-None-Match gets an empty 304 until the catalog (or
    the user's wardrobe ordering) changes."""
    products, complete = shop_service.get_feed(db, user=user)
    body = ShopFeedResponse(
        products=[ProductResponse.model_validate(p) for p in products],
        measurements_complete=complete,
    ).model_dump_json()
    etag = f'"{hashlib.sha256(body.encode()).hexdigest()[:32]}"'
    headers = {"ETag": etag, "Cache-Control": "private, no-cache"}
    if request.headers.get("if-none-match") == etag:
        return Response(status_code=status.HTTP_304_NOT_MODIFIED, headers=headers)
    return Response(content=body, media_type="application/json", headers=headers)


@router.post("/advisor/ask", response_model=AdvisorConversationResponse)
async def advisor_ask(
    payload: AdvisorAskRequest,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
    ai: AIProvider = Depends(get_ai_provider),
) -> AdvisorConversationResponse:
    try:
        convo = await shop_service.advisor_ask(
            db,
            user=user,
            ai=ai,
            question=payload.question,
            conversation_id=payload.conversation_id,
        )
    except UsageError as e:
        raise _translate_usage(e)
    except ShopError as e:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=str(e))
    return _to_conversation(convo)


@router.get("/advisor/history", response_model=AdvisorHistoryResponse)
def advisor_history(
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> AdvisorHistoryResponse:
    convos = shop_service.advisor_history(db, user=user)
    return AdvisorHistoryResponse(conversations=[_to_conversation(c) for c in convos])


@router.get(
    "/advisor/conversations/{conversation_id}",
    response_model=AdvisorConversationResponse,
)
def advisor_conversation(
    conversation_id: UUID,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> AdvisorConversationResponse:
    try:
        convo = shop_service.get_conversation(
            db, user=user, conversation_id=conversation_id
        )
    except ShopError as e:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=str(e))
    return _to_conversation(convo)


@router.post("/buy-check", response_model=BuyDontBuyResponse)
async def buy_check(
    file: UploadFile = File(...),
    product_name: str | None = Form(default=None),
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
    ai: AIProvider = Depends(get_ai_provider),
) -> BuyDontBuyResponse:
    if file.content_type not in _ALLOWED_IMAGE_TYPES:
        raise HTTPException(
            status_code=status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
            detail=f"Unsupported content type {file.content_type!r}",
        )
    content = await file.read()
    if not content:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST, detail="Empty file upload"
        )
    if len(content) > _MAX_IMAGE_BYTES:
        raise HTTPException(
            status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
            detail=f"File exceeds {_MAX_IMAGE_BYTES} bytes",
        )
    try:
        row = await shop_service.buy_check(
            db,
            user=user,
            ai=ai,
            image_bytes=content,
            media_type=file.content_type,
            product_name=product_name,
        )
    except UsageError as e:
        raise _translate_usage(e)
    return _to_bdb(row)


@router.get("/buy-check/history", response_model=BuyDontBuyHistoryResponse)
def buy_check_history(
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> BuyDontBuyHistoryResponse:
    rows = shop_service.buy_check_history(db, user=user)
    return BuyDontBuyHistoryResponse(checks=[_to_bdb(r) for r in rows])


@router.get("/gap-analysis", response_model=GapAnalysisResponse)
def gap_analysis(
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> GapAnalysisResponse:
    """Free tier sees the top gap as a teaser (Shop handoff Trigger 4);
    Pro gets the full list."""
    gaps = [GapItem(**g) for g in shop_service.gap_analysis(db, user=user)]
    if _is_pro(user):
        return GapAnalysisResponse(gaps=gaps, is_teaser=False)
    return GapAnalysisResponse(
        gaps=gaps[:1],
        is_teaser=len(gaps) > 1,
        pro_teaser=(
            f"{len(gaps) - 1} more gaps found — upgrade to Zoura Pro for the "
            "full analysis."
        )
        if len(gaps) > 1
        else None,
    )


@router.get("/wishlist", response_model=WishlistResponse)
def wishlist(
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
    affiliate: AffiliateProvider = Depends(get_affiliate_provider),
) -> WishlistResponse:
    entries = []
    for row, product, current in shop_service.wishlist(
        db, user=user, affiliate=affiliate
    ):
        drop = (
            row.added_price_cents - current
            if current is not None and current < row.added_price_cents
            else 0
        )
        entries.append(
            WishlistEntry(
                product=ProductResponse.model_validate(product),
                added_price_cents=row.added_price_cents,
                current_price_cents=current,
                price_drop_cents=drop,
                added_at=row.created_at,
            )
        )
    return WishlistResponse(items=entries)


@router.post(
    "/wishlist", response_model=WishlistResponse, status_code=status.HTTP_201_CREATED
)
def wishlist_add(
    payload: WishlistAddRequest,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
    affiliate: AffiliateProvider = Depends(get_affiliate_provider),
) -> WishlistResponse:
    try:
        shop_service.wishlist_add(db, user=user, product_id=payload.product_id)
    except ShopError as e:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=str(e))
    return wishlist(db=db, user=user, affiliate=affiliate)


@router.delete("/wishlist/{product_id}", status_code=status.HTTP_204_NO_CONTENT)
def wishlist_remove(
    product_id: str,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> None:
    from uuid import UUID as _UUID

    try:
        pid = _UUID(product_id)
    except ValueError:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Not found")
    if not shop_service.wishlist_remove(db, user=user, product_id=pid):
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Not found")


# ---------------------------------------------------------------------------
# Browse — the Shop tab (handoff/Shop_Tab)
# ---------------------------------------------------------------------------


def _browse_filters(
    category: list[str] = Query(default_factory=list),
    colour: list[str] = Query(default_factory=list),
    price_min: float | None = Query(default=None, ge=0),
    price_max: float | None = Query(default=None, ge=0),
    occasion: list[shop_browse_service.Occasion] = Query(default_factory=list),
    size: list[str] = Query(default_factory=list),
    my_sizes: bool = False,
    on_sale: bool = False,
    q: str = Query(default="", max_length=80),
    sort: shop_browse_service.Sort = "best_match",
) -> shop_browse_service.Filters:
    """Query params → filters. Prices are in dollars (the sheet's slider)."""
    return shop_browse_service.Filters(
        categories=frozenset(category),
        colours=frozenset(c.lower() for c in colour),
        price_min_cents=None if price_min is None else int(price_min * 100),
        price_max_cents=None if price_max is None else int(price_max * 100),
        occasions=frozenset(occasion),
        sizes=frozenset(s.upper() for s in size),
        my_sizes=my_sizes,
        on_sale=on_sale,
        q=q.strip(),
        sort=sort,
    )


def _card(s: shop_browse_service.Scored, wishlisted: set) -> BrowseProduct:
    p = s.product
    return BrowseProduct(
        id=p.id,
        name=p.name,
        brand=p.brand,
        category=p.category,
        price_cents=p.price_cents,
        currency=p.currency,
        image_url=p.image_url,
        product_url=p.product_url,
        retailer=p.retailer,
        color_name=p.color_name,
        sizes=list(p.sizes or []),
        original_price_cents=p.original_price_cents,
        match=s.score if s.score else None,
        reason=s.reason,
        wishlisted=p.id in wishlisted,
    )


@router.get("/browse", response_model=ShopBrowseResponse)
def browse(
    filters: shop_browse_service.Filters = Depends(_browse_filters),
    limit: int = Query(default=20, ge=1, le=60),
    offset: int = Query(default=0, ge=0),
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> ShopBrowseResponse:
    """The Shop tab: filtered results + (first page) the gap, For you, deals,
    popular-in-your-palette and colour facets."""
    b = shop_browse_service.browse(
        db, user=user, filters=filters, limit=limit, offset=offset, sections=offset == 0
    )
    w = b.wishlisted
    return ShopBrowseResponse(
        results=[_card(s, w) for s in b.results],
        total=b.total,
        filters_active=b.filters_active,
        gap=BrowseGap(category=b.gap.category, phrase=b.gap.phrase, pairs_with=b.gap.pairs_with)
        if b.gap
        else None,
        for_you=[_card(s, w) for s in b.for_you],
        deals=[_card(s, w) for s in b.deals],
        popular=[_card(s, w) for s in b.popular],
        colour_facets=b.colour_facets,
        my_sizes=b.my_sizes,
    )


@router.get("/browse/count", response_model=BrowseCountResponse)
def browse_count(
    filters: shop_browse_service.Filters = Depends(_browse_filters),
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> BrowseCountResponse:
    """The filter sheet's live "Show N results"."""
    return BrowseCountResponse(count=shop_browse_service.count(db, user=user, filters=filters))
