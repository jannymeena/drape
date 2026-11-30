"""The Stylist tab (handoff/Stylist_Tab): home, chat, Buy or Skip, Gap
Analyzer."""
from __future__ import annotations

from dataclasses import asdict
from uuid import UUID

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile, status
from sqlalchemy.orm import Session

from app.api.dependencies.auth import get_current_user
from app.api.dependencies.billing import _is_pro
from app.api.dependencies.providers import (
    get_ai_provider,
    get_link_preview_provider,
    get_weather_provider,
)
from app.db.models import AdvisorConversation, BuyDontBuyResult, User
from app.db.session import get_db
from app.schemas.stylist import (
    AdvisorConversationResponse,
    AdvisorHistoryResponse,
    AdvisorMessage,
    BuyCheckLinkRequest,
    BuyDontBuyHistoryResponse,
    BuyDontBuyResponse,
    ChatOutfitSaveResponse,
    ChatOutfitWearResponse,
    FeedbackRequest,
    GapAnalyzerResponse,
    StylistHomeResponse,
)
from app.schemas.outfit import WeatherAttributionResponse
from app.services import outfit_service, stylist_service, usage_service
from app.services.billing_service import PLAN_SUMMARY
from app.services.outfit_service import OutfitError
from app.services.providers.ai.base import AIProvider, AIProviderError
from app.services.providers.link_preview.base import LinkPreviewError, LinkPreviewProvider
from app.services.providers.weather.base import WeatherProvider
from app.services.stylist_service import StylistError
from app.services.usage_service import UsageError
from app.core.localtime import user_today

router = APIRouter(prefix="/stylist", tags=["stylist"])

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


def _ai_down(err: AIProviderError) -> HTTPException:
    # Nothing was counted: the allowance is only used once there's an answer.
    return HTTPException(
        status_code=status.HTTP_502_BAD_GATEWAY,
        detail={"error": "ai_unavailable", "message": "The stylist couldn't answer just now."},
    )


def _translate(err: StylistError) -> HTTPException:
    if err.code == "not_found":
        return HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=str(err))
    return HTTPException(
        status_code=status.HTTP_409_CONFLICT,
        detail={"error": err.code, "message": str(err)},
    )


def _to_conversation(
    convo: AdvisorConversation,
    *,
    usage=None,
    weather: WeatherProvider | None = None,
) -> AdvisorConversationResponse:
    messages = [AdvisorMessage(**m) for m in convo.messages]
    attribution = None
    if weather is not None and any(m.weather for m in messages):
        attr = weather.attribution
        attribution = WeatherAttributionResponse(**asdict(attr)) if attr else None
    return AdvisorConversationResponse(
        id=convo.id,
        title=convo.title,
        messages=messages,
        updated_at=convo.updated_at,
        usage=usage,
        weather_attribution=attribution,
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
        source=row.source,
        source_url=row.source_url,
        image_url=row.image_url,
        price_cents=row.price_cents,
        currency=row.currency,
        retailer=row.retailer,
    )


async def _read_image(file: UploadFile) -> tuple[bytes, str]:
    if file.content_type not in _ALLOWED_IMAGE_TYPES:
        raise HTTPException(
            status_code=status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
            detail=f"Unsupported content type {file.content_type!r}",
        )
    content = await file.read()
    if not content:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Empty file upload")
    if len(content) > _MAX_IMAGE_BYTES:
        raise HTTPException(
            status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
            detail=f"File exceeds {_MAX_IMAGE_BYTES} bytes",
        )
    return content, file.content_type


# ─── Home ────────────────────────────────────────────────────────────────────


@router.get("/home", response_model=StylistHomeResponse)
def home(
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> StylistHomeResponse:
    return StylistHomeResponse(**stylist_service.home(db, user=user, today=user_today(user)))


# ─── Chat ────────────────────────────────────────────────────────────────────


@router.post("/chat", response_model=AdvisorConversationResponse)
async def chat(
    question: str = Form(min_length=1, max_length=stylist_service.MAX_QUESTION_LEN),
    conversation_id: UUID | None = Form(default=None),
    lat: float | None = Form(default=None),
    lon: float | None = Form(default=None),
    photo: UploadFile | None = File(default=None),
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
    ai: AIProvider = Depends(get_ai_provider),
    weather: WeatherProvider = Depends(get_weather_provider),
) -> AdvisorConversationResponse:
    """One turn. Multipart so a question can carry a photo of a piece."""
    image = await _read_image(photo) if photo is not None else None
    try:
        usage_service.ensure_available(db, user=user, resource="advisor")
        now = await outfit_service.current_weather(weather, lat=lat, lon=lon)
        convo = await stylist_service.ask(
            db,
            user=user,
            ai=ai,
            question=question.strip(),
            conversation_id=conversation_id,
            weather=now,
            photo=image,
        )
    except UsageError as e:
        raise _translate_usage(e)
    except StylistError as e:
        raise _translate(e)
    except AIProviderError as e:
        raise _ai_down(e)
    return _to_conversation(
        convo,
        usage=usage_service.get_summary(db, user=user).advisor,
        weather=weather,
    )


@router.get("/chat/history", response_model=AdvisorHistoryResponse)
def chat_history(
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> AdvisorHistoryResponse:
    convos = stylist_service.history(db, user=user)
    return AdvisorHistoryResponse(conversations=[_to_conversation(c) for c in convos])


@router.get("/chat/{conversation_id}", response_model=AdvisorConversationResponse)
def chat_conversation(
    conversation_id: UUID,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
    weather: WeatherProvider = Depends(get_weather_provider),
) -> AdvisorConversationResponse:
    try:
        convo = stylist_service.get_conversation(db, user=user, conversation_id=conversation_id)
    except StylistError as e:
        raise _translate(e)
    return _to_conversation(
        convo, usage=usage_service.get_summary(db, user=user).advisor, weather=weather
    )


@router.put(
    "/chat/{conversation_id}/messages/{index}/feedback",
    response_model=AdvisorConversationResponse,
)
def chat_feedback(
    conversation_id: UUID,
    index: int,
    payload: FeedbackRequest,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> AdvisorConversationResponse:
    try:
        convo = stylist_service.set_feedback(
            db, user=user, conversation_id=conversation_id, index=index, value=payload.value
        )
    except StylistError as e:
        raise _translate(e)
    return _to_conversation(convo)


@router.post(
    "/chat/{conversation_id}/messages/{index}/outfits/{outfit_index}/wear",
    response_model=ChatOutfitWearResponse,
)
def chat_wear(
    conversation_id: UUID,
    index: int,
    outfit_index: int,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> ChatOutfitWearResponse:
    try:
        _, outfit, toast, streak = stylist_service.wear_outfit(
            db, user=user, conversation_id=conversation_id, index=index, outfit_index=outfit_index
        )
    except StylistError as e:
        raise _translate(e)
    except OutfitError as e:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail=str(e))
    return ChatOutfitWearResponse(
        outfit_id=outfit.id, current_streak=streak.current_streak, toast=toast
    )


@router.post(
    "/chat/{conversation_id}/messages/{index}/outfits/{outfit_index}/save",
    response_model=ChatOutfitSaveResponse,
)
def chat_save(
    conversation_id: UUID,
    index: int,
    outfit_index: int,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> ChatOutfitSaveResponse:
    """Save ↔ unsave to favourites."""
    try:
        _, outfit = stylist_service.save_outfit(
            db, user=user, conversation_id=conversation_id, index=index, outfit_index=outfit_index
        )
    except StylistError as e:
        raise _translate(e)
    return ChatOutfitSaveResponse(outfit_id=outfit.id, saved=outfit.is_favorite)


# ─── Buy or Skip ─────────────────────────────────────────────────────────────


@router.post("/buy-check", response_model=BuyDontBuyResponse)
async def buy_check(
    file: UploadFile = File(...),
    product_name: str | None = Form(default=None),
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
    ai: AIProvider = Depends(get_ai_provider),
) -> BuyDontBuyResponse:
    content, media_type = await _read_image(file)
    try:
        row = await stylist_service.buy_check(
            db,
            user=user,
            ai=ai,
            image_bytes=content,
            media_type=media_type,
            product_name=product_name,
        )
    except UsageError as e:
        raise _translate_usage(e)
    except AIProviderError as e:
        raise _ai_down(e)
    return _to_bdb(row)


@router.post("/buy-check/link", response_model=BuyDontBuyResponse)
async def buy_check_link(
    payload: BuyCheckLinkRequest,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
    ai: AIProvider = Depends(get_ai_provider),
    links: LinkPreviewProvider = Depends(get_link_preview_provider),
) -> BuyDontBuyResponse:
    """Reads the product page, then judges its photo. A page we can't read
    (422 with `error` blocked | unreadable | no_image | invalid_url) doesn't
    use up a check — the app offers a screenshot instead."""
    try:
        stylist_service.check_link_allowance(db, user=user)
        try:
            preview = await links.fetch(str(payload.url))
        except LinkPreviewError as e:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail={"error": e.code, "message": str(e)},
            )
        row = await stylist_service.buy_check_link(db, user=user, ai=ai, preview=preview)
    except UsageError as e:
        raise _translate_usage(e)
    except AIProviderError as e:
        raise _ai_down(e)
    return _to_bdb(row)


@router.get("/buy-check/history", response_model=BuyDontBuyHistoryResponse)
def buy_check_history(
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> BuyDontBuyHistoryResponse:
    rows = stylist_service.buy_check_history(db, user=user)
    return BuyDontBuyHistoryResponse(
        checks=[_to_bdb(r) for r in rows],
        usage=usage_service.get_summary(db, user=user).buy_dont_buy,
    )


# ─── Gap Analyzer ────────────────────────────────────────────────────────────


@router.get("/gap-analyzer", response_model=GapAnalyzerResponse)
def gap_analyzer(
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
) -> GapAnalyzerResponse:
    """Free tier sees the top gap; Pro the full list."""
    return GapAnalyzerResponse(
        **stylist_service.gap_analyzer(db, user=user, is_pro=_is_pro(user))
    )
