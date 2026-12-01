"""Phase 5d — starter wardrobe assignment, built from AWIN products.

Brand-new users have no items, so outfit generation has nothing to draw on.
The starter wardrobe is everything we can offer: every active, tagged
catalog product in the user's genders (menswear, womenswear or both),
materialized into the wardrobe with `is_starter_wardrobe=true` and a
`product_id` link (price + buy link). Each piece carries its product's
occasions (tagged once per product by the catalog worker), so outfit
filtering needs no per-user classification.

It follows the catalog: after each feed sync and tagging run the catalog
worker calls `refresh_all`, which adds newly tagged products, drops pieces
whose product left the feed, and copies re-tagged fields onto the rest.

While the assignment is active the user is in starter mode: outfits come
only from these pieces (one look a day on Today, to shop), never mixed with
their own. The transition-tracking row counts real vs starter items; once
the user's own pieces meet every one of *their* suggested rows
(`real_wardrobe_targets`: the base mix, plus dresses for womenswear) the
starter assignment auto-deactivates and outfits switch to the user's own
pieces. From REAL_WARDROBE_MINIMUMS on, the user may switch
early ("Enable wardrobe mode", `deactivate`); in wardrobe mode their pieces
can't drop back below that minimum (`check_keeps_minimum`).

The thresholds are shared with the app — see SHARED_VALUES.md at the repo
root before changing them.
"""
from __future__ import annotations

from datetime import datetime, timezone
from typing import Optional
from uuid import UUID

import structlog
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.db.models import (
    Product,
    User,
    UserStarterWardrobe,
    WardrobeItem,
    WardrobeTransitionTracking,
)
from app.services import catalog_service

_log = structlog.get_logger("starter_wardrobe")


# The suggested mix, per category: every user's rows. A user's own list is
# `real_wardrobe_targets` (these, plus WOMENSWEAR_TARGETS for womenswear);
# once their own pieces meet every row the starter wardrobe retires on its
# own — not a blind count, ten tops don't make an outfit. Add a category by
# adding a row here (and to mobile). Mobile `seedTargets` (`target`); see
# SHARED_VALUES.md.
REAL_WARDROBE_TARGETS: dict[str, int] = {
    "tops": 5,
    "bottoms": 4,
    "shoes": 3,
    "outerwear": 2,
}

# Rows added for users shown womenswear (`counts_dresses`). Mobile
# `seedDressRow`; see SHARED_VALUES.md.
WOMENSWEAR_TARGETS: dict[str, int] = {
    "dresses": 2,
}

# The minimum: enough to style a look on its own (shoes and a layer are
# optional in styling). From here the user may enable wardrobe mode early,
# and in wardrobe mode deletes can't go below it. Mobile `seedTargets`
# (`minimum`); see SHARED_VALUES.md.
REAL_WARDROBE_MINIMUMS: dict[str, int] = {
    "tops": 2,
    "bottoms": 2,
    "shoes": 0,
    "outerwear": 0,
}

# Womenswear only: this many dresses meets the minimum in place of the tops
# and bottoms. Mobile `seedDressMinimum`; see SHARED_VALUES.md.
DRESS_MINIMUM = 2

_SEPARATES = ("tops", "bottoms")


class StarterWardrobeError(Exception):
    """Domain-level starter-wardrobe failure. Routes translate to 4xx."""

    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code


def _now() -> datetime:
    return datetime.now(timezone.utc)


# Response slug for the (single) capsule kind; the client shows it verbatim.
CAPSULE_ID = "awin_capsule"

_SEASONS_BY_WARMTH = {
    "light": ["spring", "summer"],
    "mid": ["spring", "fall"],
    "heavy": ["fall", "winter"],
}


def _catalog_is_ready(products: list[Product]) -> bool:
    """Enough is tagged to dress anyone: two tops and a bottom or a dress."""
    roles = [p.role for p in products]
    return roles.count("top") >= 2 and ("bottom" in roles or "dress" in roles)


def real_item_count(db: Session, *, user_id: UUID) -> int:
    return int(
        db.scalar(
            select(func.count(WardrobeItem.id)).where(
                WardrobeItem.user_id == user_id,
                WardrobeItem.is_starter_wardrobe.is_(False),
            )
        )
        or 0
    )


def real_counts_by_category(db: Session, *, user_id: UUID) -> dict[str, int]:
    """The user's own (non-starter) pieces per category."""
    rows = db.execute(
        select(WardrobeItem.category, func.count(WardrobeItem.id))
        .where(
            WardrobeItem.user_id == user_id,
            WardrobeItem.is_starter_wardrobe.is_(False),
        )
        .group_by(WardrobeItem.category)
    ).all()
    return {category: int(n) for category, n in rows}


def counts_dresses(user: User) -> bool:
    """Users shown womenswear: their rows add WOMENSWEAR_TARGETS, and
    dresses can stand in for tops and bottoms in the minimum."""
    return "women" in catalog_service.genders_for(user)


def real_wardrobe_targets(user: User) -> dict[str, int]:
    """The user's suggested rows: the base mix, plus the womenswear rows."""
    if counts_dresses(user):
        return {**REAL_WARDROBE_TARGETS, **WOMENSWEAR_TARGETS}
    return dict(REAL_WARDROBE_TARGETS)


def real_wardrobe_ready(counts: dict[str, int], targets: dict[str, int]) -> bool:
    """Every one of the user's rows ([targets]) is met."""
    return all(counts.get(c, 0) >= n for c, n in targets.items())


def real_wardrobe_minimum_met(counts: dict[str, int], *, dresses: bool) -> bool:
    """Every REAL_WARDROBE_MINIMUMS category is met — with [dresses],
    `DRESS_MINIMUM` dresses stand in for the tops and bottoms."""
    others = all(
        counts.get(c, 0) >= n for c, n in REAL_WARDROBE_MINIMUMS.items() if c not in _SEPARATES
    )
    separates = all(counts.get(c, 0) >= REAL_WARDROBE_MINIMUMS[c] for c in _SEPARATES)
    return others and (separates or (dresses and counts.get("dresses", 0) >= DRESS_MINIMUM))


def check_keeps_minimum(
    db: Session, *, user: User, losing: str, gaining: Optional[str] = None
) -> None:
    """Raises `below_minimum` when, in wardrobe mode, losing one of the
    user's own [losing] pieces (deleted, or re-filed as [gaining]) would take
    their wardrobe from the minimum to below it. A wardrobe already below it
    (switched before the minimum existed) isn't held hostage."""
    if losing == gaining:
        return
    assignment = get_assignment(db, user_id=user.id)
    if assignment is not None and assignment.is_active:
        return  # starter mode: outfits don't use the user's own pieces
    counts = real_counts_by_category(db, user_id=user.id)
    dresses = counts_dresses(user)
    if not real_wardrobe_minimum_met(counts, dresses=dresses):
        return
    after = dict(counts)
    after[losing] = after.get(losing, 0) - 1
    if gaining is not None:
        after[gaining] = after.get(gaining, 0) + 1
    if not real_wardrobe_minimum_met(after, dresses=dresses):
        raise StarterWardrobeError(
            "below_minimum",
            f"Your wardrobe needs {_minimum_text(dresses)} for outfits. "
            "Add a few more pieces before removing this one.",
        )


def _minimum_text(dresses: bool) -> str:
    """E.g. 'at least 2 tops and 2 bottoms (or 2 dresses)'."""
    text = (
        f"at least {REAL_WARDROBE_MINIMUMS['tops']} tops and "
        f"{REAL_WARDROBE_MINIMUMS['bottoms']} bottoms"
    )
    return text + (f" (or {DRESS_MINIMUM} dresses)" if dresses else "")


def _starter_item_count(db: Session, *, user_id: UUID) -> int:
    return int(
        db.scalar(
            select(func.count(WardrobeItem.id)).where(
                WardrobeItem.user_id == user_id,
                WardrobeItem.is_starter_wardrobe.is_(True),
            )
        )
        or 0
    )


def _copy_product(item: WardrobeItem, p: Product) -> None:
    """The product's current details onto its starter piece."""
    item.name = catalog_service.display_name(p)
    item.category = catalog_service.CATEGORY_BY_ROLE.get(p.role or "", p.category)
    item.images = [p.image_url]
    item.primary_image_url = p.image_url
    item.color_name = p.color_name
    item.formality = p.formality
    item.season = _SEASONS_BY_WARMTH.get(p.warmth or "")
    item.brand = p.brand
    item.occasions = list(p.occasions) if p.occasions else None


def _materialize_items(
    db: Session, *, user: User, products: list[Product]
) -> list[WardrobeItem]:
    rows = []
    for p in products:
        row = WardrobeItem(
            user_id=user.id,
            worn_count=0,
            is_favorite=False,
            is_starter_wardrobe=True,
            product_id=p.id,
            added_via="starter_seed",
        )
        _copy_product(row, p)
        rows.append(row)
    db.add_all(rows)
    return rows


def _delete_starter_items(db: Session, *, user_id: UUID) -> int:
    """Used when re-assigning. Returns the count deleted."""
    rows = db.scalars(
        select(WardrobeItem).where(
            WardrobeItem.user_id == user_id,
            WardrobeItem.is_starter_wardrobe.is_(True),
        )
    ).all()
    for row in rows:
        db.delete(row)
    return len(rows)


def get_assignment(db: Session, *, user_id: UUID) -> Optional[UserStarterWardrobe]:
    return db.scalar(
        select(UserStarterWardrobe).where(UserStarterWardrobe.user_id == user_id)
    )


def get_or_create_transition_row(
    db: Session, *, user_id: UUID
) -> WardrobeTransitionTracking:
    row = db.scalar(
        select(WardrobeTransitionTracking).where(
            WardrobeTransitionTracking.user_id == user_id
        )
    )
    if row is not None:
        return row
    row = WardrobeTransitionTracking(
        user_id=user_id,
        real_items_count=0,
        starter_items_count=0,
        percentage_real=0,
        blending_ratio=1.0,
        last_updated=_now(),
    )
    db.add(row)
    db.flush()
    return row


def recompute_transition(
    db: Session, *, user: User
) -> WardrobeTransitionTracking:
    """Re-counts items and updates the user's transition row.

    Called from wardrobe_service.create_item / delete_item via the
    `on_wardrobe_change` hook (Phase 5d) and from `assign` here. Also
    auto-deactivates the active starter wardrobe once the user's own pieces
    meet every one of their rows (`real_wardrobe_targets`).
    """
    row = get_or_create_transition_row(db, user_id=user.id)
    real = real_item_count(db, user_id=user.id)
    starter = _starter_item_count(db, user_id=user.id)
    total = real + starter
    pct_real = (real / total * 100.0) if total > 0 else 0.0
    # Blending ratio: starter share of the wardrobe. Drops linearly with real
    # adoption; outfit generation will use this to bias item selection.
    ratio = (starter / total) if total > 0 else 1.0

    row.real_items_count = real
    row.starter_items_count = starter
    row.percentage_real = round(pct_real, 2)
    row.blending_ratio = round(ratio, 2)
    row.last_updated = _now()

    counts = real_counts_by_category(db, user_id=user.id)
    if real_wardrobe_ready(counts, real_wardrobe_targets(user)):
        assignment = get_assignment(db, user_id=user.id)
        if assignment is not None and assignment.is_active:
            assignment.is_active = False
            assignment.deactivated_at = _now()
            assignment.deactivation_reason = "user_has_enough_items"
            _log.info(
                "starter_wardrobe.auto_deactivated",
                user_id=str(user.id),
                real_items=real,
                by_category=counts,
            )
    return row


def assign(
    db: Session, *, user: User
) -> tuple[UserStarterWardrobe, list[WardrobeItem], bool]:
    """Materialize the whole catalog for the user's genders.

    Idempotency rules:
      - No prior assignment        -> create + materialize.
      - Prior assignment, 0 real   -> re-assign (delete old starter items,
                                       reactivate, re-materialize).
      - Prior assignment, >=1 real -> no-op; return existing assignment.
        (The catalog keeps it current — `refresh`.)

    Never refuses because the catalog is thin (right after a fresh sync, or
    while AI tagging is down): the assignment is created with whatever is
    tagged — possibly nothing — and stays active, so the catalog worker's
    `refresh_all` adds pieces as they're tagged. Only Today's outfit can't be
    built until then; finishing onboarding mustn't wait on the catalog.

    Returns (assignment, materialized_items, swapped). `materialized_items` is
    empty on the no-op path; `swapped` reports whether the assignment row was
    changed/created in this call.
    """
    existing = get_assignment(db, user_id=user.id)
    real = real_item_count(db, user_id=user.id)

    if existing is not None and real >= 1:
        # User has already added real items; preserve their state.
        recompute_transition(db, user=user)
        db.commit()
        _log.info("starter_wardrobe.assign.noop", user_id=str(user.id), real_items=real)
        return existing, [], False

    picked = catalog_service.tagged_products(db, user=user)
    if not _catalog_is_ready(picked):
        _log.warning(
            "starter_wardrobe.assign.catalog_thin",
            user_id=str(user.id),
            tagged=len(picked),
        )

    if existing is not None:
        # 0 real items: clear old starter items and re-assign.
        _delete_starter_items(db, user_id=user.id)
        existing.is_active = True
        existing.assigned_at = _now()
        existing.deactivated_at = None
        existing.deactivation_reason = None
        assignment = existing
    else:
        assignment = UserStarterWardrobe(
            user_id=user.id,
            is_active=True,
            assigned_at=_now(),
        )
        db.add(assignment)

    items = _materialize_items(db, user=user, products=picked)
    db.flush()
    recompute_transition(db, user=user)
    db.commit()
    db.refresh(assignment)
    for item in items:
        db.refresh(item)

    _log.info(
        "starter_wardrobe.assigned",
        user_id=str(user.id),
        shopping_style=user.shopping_style,
        items=len(items),
    )
    return assignment, items, True


def refresh(db: Session, *, user: User) -> tuple[int, int]:
    """Keeps an active starter wardrobe in step with the catalog: adds every
    tagged product in the user's genders it lacks, drops pieces whose
    product left the feed (inactive or deleted), and copies tagged products'
    current details onto the rest. Products being re-tagged (untagged for a
    moment) are left as they are. Returns (added, removed); commits."""
    assignment = get_assignment(db, user_id=user.id)
    if assignment is None or not assignment.is_active:
        return 0, 0
    items = list(
        db.scalars(
            select(WardrobeItem).where(
                WardrobeItem.user_id == user.id,
                WardrobeItem.is_starter_wardrobe.is_(True),
            )
        ).all()
    )
    genders = catalog_service.genders_for(user)
    held = {i.product_id for i in items if i.product_id is not None}
    products = {
        p.id: p
        for p in db.scalars(
            select(Product).where(
                Product.id.in_(held)
                | (
                    Product.is_active.is_(True)
                    & Product.tagged_at.is_not(None)
                    & Product.gender.in_(genders)
                )
            )
        ).all()
    }
    removed = 0
    for item in items:
        p = products.get(item.product_id) if item.product_id else None
        if p is None or not p.is_active or p.gender not in genders:
            db.delete(item)
            removed += 1
        elif p.tagged_at is not None:
            _copy_product(item, p)
    new = [
        p
        for pid, p in products.items()
        if pid not in held and p.is_active and p.tagged_at is not None and p.gender in genders
    ]
    new.sort(key=lambda p: p.external_id)
    _materialize_items(db, user=user, products=new)
    db.flush()
    recompute_transition(db, user=user)
    db.commit()
    if new or removed:
        _log.info(
            "starter_wardrobe.refreshed",
            user_id=str(user.id),
            added=len(new),
            removed=removed,
        )
    return len(new), removed


def refresh_all(db: Session) -> int:
    """`refresh` for every active starter wardrobe (the catalog worker, after
    a sync or a tagging run). Returns how many were refreshed."""
    users = db.scalars(
        select(User)
        .join(UserStarterWardrobe, UserStarterWardrobe.user_id == User.id)
        .where(UserStarterWardrobe.is_active.is_(True))
    ).all()
    for user in users:
        refresh(db, user=user)
    return len(users)


def deactivate(
    db: Session, *, user: User, reason: str = "manual"
) -> UserStarterWardrobe:
    assignment = get_assignment(db, user_id=user.id)
    if assignment is None:
        raise StarterWardrobeError(
            "not_assigned", "User has no starter wardrobe to deactivate"
        )
    if not assignment.is_active:
        # Idempotent: deactivating an already-inactive assignment returns the
        # current row without altering it. Avoids 4xx for race-style retries.
        return assignment
    counts = real_counts_by_category(db, user_id=user.id)
    dresses = counts_dresses(user)
    if not real_wardrobe_minimum_met(counts, dresses=dresses):
        # "Enable wardrobe mode" is offered from the minimum on: with less,
        # Today would have nothing of the user's own to style.
        raise StarterWardrobeError(
            "below_minimum",
            f"Wardrobe mode needs {_minimum_text(dresses)} of your own first.",
        )
    assignment.is_active = False
    assignment.deactivated_at = _now()
    assignment.deactivation_reason = reason
    db.commit()
    db.refresh(assignment)
    _log.info(
        "starter_wardrobe.deactivated",
        user_id=str(user.id),
        reason=reason,
    )
    return assignment
