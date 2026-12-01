"""Phase 5c — wardrobe items service.

Tenant isolation is non-negotiable: every read/write is scoped to user.id and
returns a domain `WardrobeError("not_found", ...)` rather than raw 404s, so
the route layer can map cleanly. Cross-user access is impossible to express
through this API surface — there's no item-by-id-without-user lookup.
"""
from __future__ import annotations

from datetime import date, datetime, timezone
from typing import Optional
from uuid import UUID

import structlog
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from sqlalchemy import select  # noqa: F401  -- used below

from app.db.models import Outfit, User, WardrobeItem, WardrobeWearLog
from app.schemas.wardrobe import (
    LogWornRequest,
    WardrobeItemCreate,
    WardrobeItemUpdate,
    WardrobeListQuery,
)
from app.services import (
    cutout_service,
    entitlement_service,
    image_job_service,
    item_occasion_service,
    referral_service,
    starter_wardrobe_service,
)
from app.services.providers.garment_image.base import (
    GarmentImageError,
    GarmentImageProvider,
)
from app.services.providers.image.base import ImageStorageProvider

# CTO doc: max 4 photos per item.
MAX_IMAGES_PER_ITEM = 4

# CTO doc 3 §"Free tier" — 30 real (non-starter) items free; Pro unlimited.
FREE_TIER_REAL_ITEM_LIMIT = 30

_log = structlog.get_logger("wardrobe")


class WardrobeError(Exception):
    """Domain-level wardrobe failure. Routes translate to 4xx."""

    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _today() -> date:
    return _now().date()


def _compute_cost_per_wear(price: Optional[float], worn_count: int) -> Optional[float]:
    if price is None or worn_count <= 0:
        return None
    return round(float(price) / worn_count, 2)


def _get_owned(db: Session, *, user: User, item_id: UUID) -> WardrobeItem:
    item = db.scalar(
        select(WardrobeItem).where(
            WardrobeItem.id == item_id, WardrobeItem.user_id == user.id
        )
    )
    if item is None:
        raise WardrobeError("not_found", "Wardrobe item not found")
    return item


def list_for_user(
    db: Session, *, user: User, query: WardrobeListQuery
) -> tuple[list[WardrobeItem], int]:
    base = select(WardrobeItem).where(WardrobeItem.user_id == user.id)
    # Starter items are listed only in starter mode — while the starter
    # wardrobe is active, the same test Today uses (`outfit_service.
    # wardrobe_mode`). In wardrobe mode (retired once the user's own
    # pieces meet their real_wardrobe_targets, turned off, or never assigned) the
    # user sees only their own pieces: doc 3 §Banner States 3, "user now sees 100% real wardrobe". The
    # rows are kept rather than deleted so the transition counts stay
    # auditable and a re-assign can revive them; this is the one place that
    # decides whether they're visible.
    #
    # An explicit `is_starter_wardrobe` filter still wins, so a caller that
    # asks for starter items (the transition screens) still gets them.
    if query.is_starter_wardrobe is None and not _starter_active(db, user=user):
        base = base.where(WardrobeItem.is_starter_wardrobe.is_(False))
    if query.category is not None:
        base = base.where(WardrobeItem.category == query.category)
    if query.is_favorite is not None:
        base = base.where(WardrobeItem.is_favorite.is_(query.is_favorite))
    if query.is_starter_wardrobe is not None:
        base = base.where(WardrobeItem.is_starter_wardrobe.is_(query.is_starter_wardrobe))

    total = db.scalar(
        select(func.count()).select_from(base.subquery())
    ) or 0

    rows = (
        db.scalars(
            # The user's own pieces first, then the starter ones (starter
            # mode shows both); newest first within each.
            base.order_by(
                WardrobeItem.is_starter_wardrobe.asc(),
                WardrobeItem.created_at.desc(),
            )
            .limit(query.limit)
            .offset(query.offset)
        )
        .all()
    )
    return list(rows), int(total)


def _starter_active(db: Session, *, user: User) -> bool:
    """True in starter mode: the user has a starter wardrobe and it's active.
    Imported locally — starter_wardrobe_service calls back into this module
    on wardrobe changes."""
    from app.services import starter_wardrobe_service

    assignment = starter_wardrobe_service.get_assignment(db, user_id=user.id)
    return assignment is not None and assignment.is_active


def _real_item_count(db: Session, *, user_id: UUID) -> int:
    return int(
        db.scalar(
            select(func.count(WardrobeItem.id)).where(
                WardrobeItem.user_id == user_id,
                WardrobeItem.is_starter_wardrobe.is_(False),
            )
        )
        or 0
    )


def _enforce_free_item_limit(db: Session, *, user: User) -> None:
    """Free tier caps real wardrobe items at FREE_TIER_REAL_ITEM_LIMIT. Starter
    items don't count — they exist whether the user invited them or not."""
    if entitlement_service.is_pro(user):
        return
    real = _real_item_count(db, user_id=user.id)
    if real >= FREE_TIER_REAL_ITEM_LIMIT:
        raise WardrobeError(
            "limit_reached",
            f"Free-tier wardrobe is capped at {FREE_TIER_REAL_ITEM_LIMIT} real items "
            f"(you have {real}). Upgrade to Zoura Pro for unlimited storage.",
        )


def create_item(
    db: Session, *, user: User, payload: WardrobeItemCreate
) -> WardrobeItem:
    _enforce_free_item_limit(db, user=user)
    detection = payload.ai_detection
    item = WardrobeItem(
        user_id=user.id,
        worn_count=0,
        is_favorite=False,
        is_starter_wardrobe=False,
        ai_detection_confidence=detection.confidence if detection else None,
        **payload.model_dump(),
    )
    item.cost_per_wear = _compute_cost_per_wear(payload.purchase_price, 0)
    db.add(item)
    db.flush()
    starter_wardrobe_service.recompute_transition(db, user=user)
    referral_service.on_wardrobe_change(db, user=user)
    db.commit()
    db.refresh(item)
    _log.info(
        "wardrobe.item.created",
        user_id=str(user.id),
        item_id=str(item.id),
        category=item.category,
    )
    return item


def _check_keeps_minimum(
    db: Session, *, user: User, losing: str, gaining: Optional[str] = None
) -> None:
    """In wardrobe mode, the user's own pieces can't drop below the minimum
    (`starter_wardrobe_service.check_keeps_minimum`)."""
    try:
        starter_wardrobe_service.check_keeps_minimum(
            db, user=user, losing=losing, gaining=gaining
        )
    except starter_wardrobe_service.StarterWardrobeError as e:
        raise WardrobeError(e.code, str(e)) from e


def get_item(db: Session, *, user: User, item_id: UUID) -> WardrobeItem:
    return _get_owned(db, user=user, item_id=item_id)


def update_item(
    db: Session, *, user: User, item_id: UUID, payload: WardrobeItemUpdate
) -> WardrobeItem:
    item = _get_owned(db, user=user, item_id=item_id)
    changes = payload.model_dump(exclude_unset=True)
    if not item.is_starter_wardrobe and changes.get("category") not in (None, item.category):
        # Re-filing a piece takes it out of its category's count.
        _check_keeps_minimum(db, user=user, losing=item.category, gaining=changes["category"])
    for k, v in changes.items():
        setattr(item, k, v)
    if "purchase_price" in changes:
        item.cost_per_wear = _compute_cost_per_wear(item.purchase_price, item.worn_count)
    if item_occasion_service.CLASSIFIED_FIELDS & changes.keys():
        # What the piece is changed: classify its occasions again before
        # it's next styled.
        item.occasions = None
    if "images" in changes:
        # A shot removed (or the last photo) moves the state on.
        image_job_service.sync_mannequin_state(db, item)
    db.commit()
    db.refresh(item)
    _log.info(
        "wardrobe.item.updated",
        user_id=str(user.id),
        item_id=str(item.id),
        fields=list(changes.keys()),
    )
    return item


def delete_item(db: Session, *, user: User, item_id: UUID) -> None:
    item = _get_owned(db, user=user, item_id=item_id)
    if not item.is_starter_wardrobe:
        _check_keeps_minimum(db, user=user, losing=item.category)
    db.delete(item)
    db.flush()
    starter_wardrobe_service.recompute_transition(db, user=user)
    db.commit()
    _log.info("wardrobe.item.deleted", user_id=str(user.id), item_id=str(item_id))


def log_worn(
    db: Session, *, user: User, item_id: UUID, payload: LogWornRequest
) -> tuple[WardrobeItem, bool]:
    """Idempotent per (user, item, day): logging the same item twice on the
    same day is a no-op for worn_count but still returns the current row."""
    item = _get_owned(db, user=user, item_id=item_id)
    when = payload.worn_date or _today()
    log_row = WardrobeWearLog(
        user_id=user.id, item_id=item.id, worn_date=when, logged_at=_now()
    )
    db.add(log_row)
    already = False
    try:
        db.flush()
    except IntegrityError:
        db.rollback()
        already = True

    if not already:
        item.worn_count += 1
        # last_worn tracks the most recent date, regardless of order of inserts.
        if item.last_worn is None or when > item.last_worn:
            item.last_worn = when
        item.cost_per_wear = _compute_cost_per_wear(item.purchase_price, item.worn_count)
    db.commit()
    db.refresh(item)
    _log.info(
        "wardrobe.item.worn",
        user_id=str(user.id),
        item_id=str(item.id),
        worn_date=str(when),
        already_logged_today=already,
    )
    return item, already


def record_outfit_wear(
    db: Session, *, user: User, item_ids: list[UUID], worn_date: date
) -> int:
    """Log one wear per wardrobe item of an outfit the user just logged, so
    item-level analytics (utilization, unworn, cost per wear) see outfit logs.
    Same per-(user, item, day) idempotency as `log_worn`; items the user no
    longer owns are skipped. Flushes only — the caller commits. Returns the
    number of new wear rows."""
    if not item_ids:
        return 0
    items = db.scalars(
        select(WardrobeItem).where(
            WardrobeItem.user_id == user.id, WardrobeItem.id.in_(item_ids)
        )
    ).all()
    logged = 0
    for item in items:
        try:
            with db.begin_nested():
                db.add(
                    WardrobeWearLog(
                        user_id=user.id,
                        item_id=item.id,
                        worn_date=worn_date,
                        logged_at=_now(),
                    )
                )
        except IntegrityError:
            continue
        item.worn_count += 1
        if item.last_worn is None or worn_date > item.last_worn:
            item.last_worn = worn_date
        item.cost_per_wear = _compute_cost_per_wear(item.purchase_price, item.worn_count)
        logged += 1
    return logged


def add_images(
    db: Session,
    *,
    user: User,
    item_id: UUID,
    uploads: list[tuple[bytes, str]],
    storage: ImageStorageProvider,
) -> WardrobeItem:
    """Persist `uploads` (each `(bytes, content_type)`) to image storage and
    append the resulting URLs to `wardrobe_items.images`. Sets `primary_image_url`
    if the item had none. Caps total images at MAX_IMAGES_PER_ITEM."""
    item = _get_owned(db, user=user, item_id=item_id)
    existing = list(item.images or [])
    if len(existing) + len(uploads) > MAX_IMAGES_PER_ITEM:
        raise WardrobeError(
            "too_many_images",
            f"At most {MAX_IMAGES_PER_ITEM} images per item "
            f"(have {len(existing)}, trying to add {len(uploads)}).",
        )
    new_urls: list[str] = []
    for content, content_type in uploads:
        url = storage.upload(
            content=content,
            content_type=content_type,
            key_hint=f"wardrobe/{user.id}/{item.id}",
        )
        new_urls.append(url)
    item.images = existing + new_urls
    if not item.primary_image_url and new_urls:
        item.primary_image_url = new_urls[0]
    db.commit()
    db.refresh(item)
    _log.info(
        "wardrobe.item.images_added",
        user_id=str(user.id),
        item_id=str(item.id),
        added=len(new_urls),
        total=len(item.images or []),
    )
    return item


def add_images_and_queue(
    db: Session,
    *,
    user: User,
    item_id: UUID,
    uploads: list[tuple[bytes, str]],
    storage: ImageStorageProvider,
    make_images: bool,
) -> WardrobeItem:
    """`add_images`, then — when an image model is set up ([make_images]) —
    queues each new photo's ghost-mannequin shot and the item's cut-out for
    the image worker (image_job_service). The upload doesn't wait for them:
    they land on the item as they're made."""
    before = len(_get_owned(db, user=user, item_id=item_id).images or [])
    item = add_images(
        db, user=user, item_id=item_id, uploads=uploads, storage=storage
    )
    if make_images:
        image_job_service.enqueue_for_upload(
            db,
            item=item,
            photo_urls=list(item.images or [])[before:],
            max_images=MAX_IMAGES_PER_ITEM,
        )
        db.refresh(item)
    return item


def save_cutout(
    db: Session,
    *,
    item: WardrobeItem,
    cut: cutout_service.Cutout,
    storage: ImageStorageProvider,
) -> WardrobeItem:
    """Stores [cut] as [item]'s cut-out, and puts it on the saved outfits
    that hold the item — they carry a snapshot of their pieces, made when
    the outfit was, so an item that gets its cut-out later shows it there
    too."""
    item.cutout_url = storage.upload(
        content=cut.content,
        content_type=cut.content_type,
        key_hint=f"wardrobe/{item.user_id}/{item.id}-cutout",
    )
    item.cutout_box = list(cut.box)
    item_id = str(item.id)
    outfits = db.scalars(
        select(Outfit).where(
            Outfit.user_id == item.user_id,
            Outfit.items.contains([{"item_id": item_id}]),
        )
    ).all()
    for outfit in outfits:
        outfit.items = [
            {**piece, "cutout_url": item.cutout_url, "cutout_box": item.cutout_box}
            if piece.get("item_id") == item_id
            else piece
            for piece in outfit.items or []
        ]
    db.commit()
    db.refresh(item)
    _log.info(
        "wardrobe.item.cutout_added",
        user_id=str(item.user_id),
        item_id=item_id,
        outfits_updated=len(outfits),
    )
    return item


def toggle_favorite(
    db: Session, *, user: User, item_id: UUID
) -> WardrobeItem:
    item = _get_owned(db, user=user, item_id=item_id)
    item.is_favorite = not item.is_favorite
    item.favorited_at = _now() if item.is_favorite else None
    db.commit()
    db.refresh(item)
    _log.info(
        "wardrobe.item.favorited",
        user_id=str(user.id),
        item_id=str(item.id),
        is_favorite=item.is_favorite,
    )
    return item
