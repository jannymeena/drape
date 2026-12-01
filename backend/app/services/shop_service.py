"""Shop backend (2.4 — items 7a, 7d, 7e).

- Feed (7a): the synced catalog (the catalog worker owns syncing — see
  catalog_service) in the user's genders, ordered profile-aware; carries the
  measurements gate flag.
- Gap Analysis (7d): deterministic heuristic over wardrobe category coverage
  (no AI call — cheap, testable; outfit-unlock counts are combinatorial).
  Today's "Fill a gap", the Shop and the Stylist's Gap Analyzer read it.
- Wishlist (7e): saved products; price at save time vs provider live price
  marks drops.

The AI chat and Buy or Skip live in stylist_service (the Stylist tab).
"""
from __future__ import annotations

from typing import Optional
from uuid import UUID

import structlog
from sqlalchemy import or_, select
from sqlalchemy.orm import Session

from app.db.models import (
    Product,
    User,
    UserMeasurements,
    WardrobeItem,
    WishlistItem,
)
from app.services import catalog_service, starter_wardrobe_service
from app.services.providers.affiliate.base import AffiliateProvider

_log = structlog.get_logger("shop")


class ShopError(Exception):
    """Domain-level shop failure. Routes translate to 4xx."""

    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code


# ---------------------------------------------------------------------------
# 7a — products + feed
# ---------------------------------------------------------------------------


def measurements_complete(db: Session, *, user_id: UUID) -> bool:
    return bool(
        db.scalar(
            select(UserMeasurements.is_complete).where(
                UserMeasurements.user_id == user_id
            )
        )
    )


def get_feed(db: Session, *, user: User) -> tuple[list[Product], bool]:
    """Active products in the user's genders (untagged products from an
    unmapped advertiser have no gender yet and are included) + whether fit
    features are unlocked. Ordering is a light profile-aware touch: the user's
    wardrobe's thinnest categories surface first (the feed doubles as
    gap-filling)."""
    products = list(
        db.scalars(
            select(Product).where(
                Product.is_active.is_(True),
                or_(
                    Product.gender.in_(catalog_service.genders_for(user)),
                    Product.gender.is_(None),
                ),
            )
        ).all()
    )
    products = catalog_service.within_budget(user, products)
    counts: dict[str, int] = {}
    for item in db.scalars(
        select(WardrobeItem).where(WardrobeItem.user_id == user.id)
    ).all():
        counts[item.category] = counts.get(item.category, 0) + 1
    products.sort(key=lambda p: (counts.get(p.category, 0), p.category, p.name))
    return products, measurements_complete(db, user_id=user.id)


# ---------------------------------------------------------------------------
# 7d — gap analysis (deterministic heuristic; no AI spend)
# ---------------------------------------------------------------------------

# What a "complete" versatile wardrobe roughly needs per category — the base
# mix that retires the starter wardrobe (womenswear's dress row isn't a gap
# category: it has no why-text or pairing here) — and which categories each one
# combines with (drives the outfit-unlock estimate).
GAP_TARGETS = starter_wardrobe_service.REAL_WARDROBE_TARGETS
# Why each category is worth filling — shown on Today's "Fill a gap" card
# and the gap screen, after how many the user has.
_GAP_WHY: dict[str, str] = {
    "tops": (
        "Tops set the tone of a look and get worn the most, so a few more "
        "keep your outfits from repeating."
    ),
    "bottoms": (
        "Bottoms anchor every outfit — one neutral pair goes with nearly "
        "every top you own."
    ),
    "shoes": (
        "Every outfit needs shoes: a casual pair, a smart pair and one for "
        "bad weather carry you through most days."
    ),
    "outerwear": (
        "An outer layer carries your looks through cold and rain days, and "
        "dresses up a simple outfit."
    ),
}
COMBINES_WITH: dict[str, tuple[str, ...]] = {
    "tops": ("bottoms", "shoes"),
    "bottoms": ("tops", "shoes"),
    "shoes": ("tops", "bottoms"),
    "outerwear": ("tops", "bottoms"),
}


def gap_analysis(db: Session, *, user: User) -> list[dict]:
    """Missing-category recommendations, biggest gap first. Each gap carries an
    outfit-unlock estimate: one new item combines with what the user already
    owns in its complementary categories. Only the user's own pieces count —
    starter-wardrobe items are stand-ins, not what they own."""
    counts: dict[str, int] = {}
    for item in db.scalars(
        select(WardrobeItem).where(
            WardrobeItem.user_id == user.id,
            WardrobeItem.is_starter_wardrobe.is_(False),
        )
    ).all():
        counts[item.category] = counts.get(item.category, 0) + 1

    gaps: list[dict] = []
    for category, target in GAP_TARGETS.items():
        have = counts.get(category, 0)
        if have >= target:
            continue
        unlocked = 1
        for other in COMBINES_WITH[category]:
            unlocked *= max(counts.get(other, 0), 1)
        gaps.append(
            {
                "category": category,
                "have": have,
                "recommended": target,
                "reason": (
                    f"You have {have} of the {target} {category} most weeks "
                    f"need. {_GAP_WHY[category]}"
                ),
                "outfits_unlocked": unlocked,
            }
        )
    gaps.sort(key=lambda g: (g["have"] - g["recommended"], -g["outfits_unlocked"]))
    return gaps


# ---------------------------------------------------------------------------
# 7e — wishlist
# ---------------------------------------------------------------------------


def wishlist_add(db: Session, *, user: User, product_id: UUID) -> WishlistItem:
    product = db.get(Product, product_id)
    if product is None or not product.is_active:
        raise ShopError("not_found", "Product not found")
    row = db.scalar(
        select(WishlistItem).where(
            WishlistItem.user_id == user.id,
            WishlistItem.product_id == product_id,
        )
    )
    if row is not None:
        return row  # idempotent
    row = WishlistItem(
        user_id=user.id,
        product_id=product_id,
        added_price_cents=product.price_cents,
    )
    db.add(row)
    db.commit()
    db.refresh(row)
    return row


def wishlist_remove(db: Session, *, user: User, product_id: UUID) -> bool:
    row = db.scalar(
        select(WishlistItem).where(
            WishlistItem.user_id == user.id,
            WishlistItem.product_id == product_id,
        )
    )
    if row is None:
        return False
    db.delete(row)
    db.commit()
    return True


def wishlist(
    db: Session, *, user: User, affiliate: AffiliateProvider
) -> list[tuple[WishlistItem, Product, Optional[int]]]:
    """(saved item, product, current price). A current price below the saved
    price is a drop — the client renders the delta."""
    rows = list(
        db.scalars(
            select(WishlistItem)
            .where(WishlistItem.user_id == user.id)
            .order_by(WishlistItem.created_at.desc())
            # §3.1 pagination cap — each row also costs an affiliate price
            # lookup below, so an unbounded wishlist is a fan-out risk too.
            .limit(200)
        ).all()
    )
    out = []
    for row in rows:
        product = db.get(Product, row.product_id)
        if product is None:
            continue
        current = affiliate.current_price_cents(product.external_id)
        out.append((row, product, current))
    return out
