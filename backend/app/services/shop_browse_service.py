"""The Shop tab (`handoff/Shop_Tab`): the catalog for this user — filtered,
sorted and searched — with the sections around it:

- **Gap**: the wardrobe's biggest gap (`shop_service.gap_analysis`) and how
  many of the user's pieces it would pair with.
- **For you**: the best-scoring products, each with a match % and one reason.
- **Deals**: products on sale (an original price above the price) that the
  user needs — in a gap category or pairing with several of their pieces.
  Empty while the feeds carry no sale prices.
- **Results** ("Curated essentials"): the filtered, sorted list, paged.
- **Popular in your palette**: when nothing matches the filters.

The match score (0–100) is rules over the style profile and wardrobe, no AI:
palette 30, formality 25, pairings 20, occasions 15, budget 10. With
personalization off, everyone scores the same and best match falls back to
the day's order.
"""
from __future__ import annotations

import hashlib
from dataclasses import dataclass, field
from datetime import date
from typing import Iterable, Literal, Optional

from sqlalchemy import or_, select
from sqlalchemy.orm import Session

from app.core.localtime import user_today
from app.db.models import Product, User, WardrobeItem, WishlistItem
from app.services import catalog_service, colours, shop_service

Sort = Literal["best_match", "price_asc", "price_desc", "newest"]
Occasion = Literal["work", "casual", "evening", "weekend", "travel"]

# The filter sheet's occasions → the catalog's occasion tags.
OCCASION_GROUPS: dict[str, frozenset[str]] = {
    "work": frozenset({"work", "interview"}),
    "casual": frozenset({"casual"}),
    "evening": frozenset({"date_night", "night_out", "wedding_guest"}),
    "weekend": frozenset({"brunch", "beach"}),
    "travel": frozenset({"travel"}),
}

# Which of the user's sizes applies to a category ("Use my sizes").
_SIZE_FOR = {"tops": "tops", "outerwear": "tops", "bottoms": "bottoms", "dresses": "dresses", "shoes": "shoes"}

_RANK = {"casual": 0, "smart_casual": 1, "formal": 2}
_DAY_FORMALITY = {"athleisure": "casual", "casual": "casual", "smart_casual": "smart_casual", "business": "formal", "formal": "formal"}
_DRESS_CODE = {"casual": "casual", "smart_casual": "smart_casual", "business_casual": "smart_casual", "business_formal": "formal"}
# Pieces a product of one role is worn with.
_PAIRS_WITH = {
    "top": ("bottom", "shoes", "outerwear"),
    "bottom": ("top", "shoes", "outerwear"),
    "dress": ("shoes", "outerwear", "accessory"),
    "outerwear": ("top", "bottom", "dress"),
    "shoes": ("top", "bottom", "dress"),
    "accessory": ("top", "bottom", "dress"),
}
_GAP_PHRASE = {
    "tops": "a versatile top",
    "bottoms": "a neutral pair of trousers",
    "shoes": "a pair of everyday shoes",
    "outerwear": "a neutral tailored outer layer",
}
FOR_YOU_SIZE = 10
DEALS_SIZE = 6
POPULAR_SIZE = 6


@dataclass(frozen=True)
class Filters:
    categories: frozenset[str] = frozenset()
    colours: frozenset[str] = frozenset()  # colour families
    price_min_cents: Optional[int] = None
    price_max_cents: Optional[int] = None
    occasions: frozenset[str] = frozenset()  # OCCASION_GROUPS keys
    sizes: frozenset[str] = frozenset()
    my_sizes: bool = False
    on_sale: bool = False
    q: str = ""
    sort: Sort = "best_match"

    @property
    def active(self) -> int:
        """How many filters are set (the Filters chip's count); sort isn't one."""
        return sum(
            (
                bool(self.categories),
                bool(self.colours),
                self.price_min_cents is not None or self.price_max_cents is not None,
                bool(self.occasions),
                bool(self.sizes) or self.my_sizes,
                self.on_sale,
            )
        )


@dataclass(frozen=True)
class Scored:
    product: Product
    score: int  # 0-100
    reason: Optional[str]  # Fills a gap | Pairs with N | Staple | In your palette
    pairs: int


@dataclass(frozen=True)
class Gap:
    category: str
    phrase: str  # "a neutral tailored outer layer"
    pairs_with: int  # the user's pieces it would go with


@dataclass
class Browse:
    results: list[Scored]
    total: int
    filters_active: int
    gap: Optional[Gap] = None
    for_you: list[Scored] = field(default_factory=list)
    deals: list[Scored] = field(default_factory=list)
    popular: list[Scored] = field(default_factory=list)
    colour_facets: list[str] = field(default_factory=list)
    my_sizes: dict[str, str] = field(default_factory=dict)
    # Anything in the shop is on sale right now (the filter sheet hides
    # "On sale only" when nothing is — the feed may carry no RRPs).
    sale_available: bool = False
    wishlisted: set = field(default_factory=set)


# ---------------------------------------------------------------------------
# Scoring
# ---------------------------------------------------------------------------


class _Profile:
    """What scoring needs from the user, read once."""

    def __init__(self, db: Session, user: User) -> None:
        sp = (user.style_profile or {}) if user.personalize else {}
        self.personal = user.personalize
        self.palette: frozenset[str] = frozenset().union(
            *(colours.PALETTE_FAMILIES.get(p, frozenset()) for p in sp.get("color_palettes") or [])
        )
        self.avoid: frozenset[str] = frozenset().union(
            *(colours.AVOID_FAMILIES.get(a, frozenset()) for a in sp.get("avoid_colors") or [])
        )
        self.formality = _DRESS_CODE.get(sp.get("dress_code") or "") or _DAY_FORMALITY.get(
            sp.get("day_formality") or ""
        )
        occ: set[str] = {"casual"}
        if any(o != "not_working" for o in sp.get("occupations") or []):
            occ |= {"work"}
        if sp.get("impression_goal") in ("dating", "both"):
            occ |= {"date_night"}
        self.occasions = frozenset(occ)
        self.budget_cap = catalog_service.BUDGET_CAP_CENTS.get(sp.get("budget_band") or "")
        self.has_budget = bool(sp.get("budget_band"))
        own = db.scalars(
            select(WardrobeItem).where(
                WardrobeItem.user_id == user.id, WardrobeItem.is_starter_wardrobe.is_(False)
            )
        ).all()
        self.own = [
            (catalog_service.ROLE_BY_CATEGORY.get(i.category, i.category), i.formality, colours.colour_family(i.color_name))
            for i in own
        ]
        self.gap_categories = frozenset(g["category"] for g in shop_service.gap_analysis(db, user=user))

    def pairs(self, p: Product) -> int:
        """The user's own pieces [p] would be worn with: a complementary role,
        formality at most a step apart, colours that don't clash."""
        role = p.role or catalog_service.ROLE_BY_CATEGORY.get(p.category)
        partners = _PAIRS_WITH.get(role or "", ())
        fam = colours.colour_family(p.color_name)
        n = 0
        for own_role, own_formality, own_fam in self.own:
            if own_role not in partners:
                continue
            if p.formality in _RANK and own_formality in _RANK and abs(_RANK[p.formality] - _RANK[own_formality]) > 1:
                continue
            if fam and own_fam and not (colours.is_neutral(fam) or colours.is_neutral(own_fam) or fam == own_fam):
                continue
            n += 1
        return n

    def score(self, p: Product) -> Scored:
        fam = colours.colour_family(p.color_name)
        pairs = self.pairs(p)
        if not self.personal:
            return Scored(p, 0, None, pairs)
        # Palette (30).
        if fam and fam in self.avoid:
            palette = 0
        elif fam and fam in self.palette:
            palette = 30
        elif fam and colours.is_neutral(fam):
            palette = 20
        else:
            palette = 10 if fam else 15
        # Formality (25).
        if self.formality and p.formality in _RANK:
            formality = (25, 12, 0)[abs(_RANK[self.formality] - _RANK[p.formality])]
        else:
            formality = 15
        # Pairings (20), occasions (15), budget (10).
        pairing = min(pairs, 10) * 2
        occasions = 15 if self.occasions & set(p.occasions or []) else 5
        if self.budget_cap is None:
            budget = 10 if self.has_budget else 6
        else:
            budget = 10 if p.price_cents <= self.budget_cap else 0
        score = palette + formality + pairing + occasions + budget
        if p.category in self.gap_categories:
            reason = "Fills a gap"
        elif pairs >= 3:
            reason = f"Pairs with {pairs}"
        elif fam and colours.is_neutral(fam) and p.role in ("top", "bottom", "shoes"):
            reason = "Staple"
        elif fam and fam in self.palette:
            reason = "In your palette"
        else:
            reason = None
        return Scored(p, min(score, 100), reason, pairs)


# ---------------------------------------------------------------------------
# Filtering
# ---------------------------------------------------------------------------


def _pool(db: Session, user: User) -> list[Product]:
    """The user's shoppable catalog: active, their genders (or not yet
    gendered), within their budget when they asked."""
    rows = db.scalars(
        select(Product).where(
            Product.is_active.is_(True),
            or_(
                Product.gender.in_(catalog_service.genders_for(user)),
                Product.gender.is_(None),
            ),
        )
    ).all()
    return catalog_service.within_budget(user, list(rows))


def _matches(p: Product, f: Filters, my_sizes: dict[str, str]) -> bool:
    if f.categories and p.category not in f.categories:
        return False
    if f.colours and colours.colour_family(p.color_name) not in f.colours:
        return False
    if f.price_min_cents is not None and p.price_cents < f.price_min_cents:
        return False
    if f.price_max_cents is not None and p.price_cents > f.price_max_cents:
        return False
    if f.occasions:
        wanted = frozenset().union(*(OCCASION_GROUPS.get(o, frozenset()) for o in f.occasions))
        if not wanted & set(p.occasions or []):
            return False
    if f.on_sale and not (p.original_price_cents and p.original_price_cents > p.price_cents):
        return False
    have = set(p.sizes or [])
    if f.sizes and have and not (have & f.sizes):
        return False
    if f.my_sizes and have:
        mine = my_sizes.get(_SIZE_FOR.get(p.category, ""), "")
        if mine and mine.upper() not in {s.upper() for s in have}:
            return False
    if f.q:
        hay = " ".join(
            filter(None, (p.name, p.brand, p.category, p.color_name, p.retailer))
        ).lower()
        if not all(word in hay for word in f.q.lower().split()):
            return False
    return True


def _daily(user: User, day: date, p: Product) -> str:
    return hashlib.sha256(f"{user.id}:{day.isoformat()}:{p.id}".encode()).hexdigest()


def _sorted(items: Iterable[Scored], sort: Sort, user: User, day: date) -> list[Scored]:
    items = list(items)
    if sort == "price_asc":
        return sorted(items, key=lambda s: (s.product.price_cents, s.product.name))
    if sort == "price_desc":
        return sorted(items, key=lambda s: (-s.product.price_cents, s.product.name))
    if sort == "newest":
        return sorted(items, key=lambda s: s.product.created_at, reverse=True)
    return sorted(items, key=lambda s: (-s.score, _daily(user, day, s.product)))


def _my_sizes(user: User) -> dict[str, str]:
    sizes = (user.style_profile or {}).get("sizes") or {}
    return {k: v for k, v in sizes.items() if v}


# ---------------------------------------------------------------------------
# Entry points
# ---------------------------------------------------------------------------


def count(db: Session, *, user: User, filters: Filters) -> int:
    """How many products match (the filter sheet's "Show N results")."""
    mine = _my_sizes(user)
    return sum(1 for p in _pool(db, user) if _matches(p, filters, mine))


def browse(
    db: Session,
    *,
    user: User,
    filters: Filters,
    limit: int = 20,
    offset: int = 0,
    sections: bool = True,
) -> Browse:
    day = user_today(user)
    pool = _pool(db, user)
    profile = _Profile(db, user)
    mine = _my_sizes(user)
    scored = {p.id: profile.score(p) for p in pool}

    matching = [scored[p.id] for p in pool if _matches(p, filters, mine)]
    ordered = _sorted(matching, filters.sort, user, day)
    out = Browse(
        results=ordered[offset : offset + limit],
        total=len(ordered),
        filters_active=filters.active,
        my_sizes=mine,
        sale_available=any(
            (p.original_price_cents or 0) > p.price_cents for p in pool
        ),
    )
    if sections:
        everyone = _sorted(scored.values(), "best_match", user, day)
        gaps = shop_service.gap_analysis(db, user=user)
        if gaps:
            top = gaps[0]
            partners = {
                "tops": ("bottom", "shoes", "outerwear"),
                "bottoms": ("top", "shoes", "outerwear"),
                "shoes": ("top", "bottom", "dress"),
                "outerwear": ("top", "bottom", "dress"),
            }.get(top["category"], ())
            out.gap = Gap(
                category=top["category"],
                phrase=_GAP_PHRASE.get(top["category"], top["category"]),
                pairs_with=sum(1 for role, _, _ in profile.own if role in partners),
            )
        out.for_you = everyone[:FOR_YOU_SIZE]
        out.deals = [
            s
            for s in everyone
            if s.product.original_price_cents
            and s.product.original_price_cents > s.product.price_cents
            and (s.product.category in profile.gap_categories or s.pairs >= 3)
        ][:DEALS_SIZE]
        if not ordered:
            out.popular = [
                s
                for s in everyone
                if colours.colour_family(s.product.color_name) in profile.palette
            ][:POPULAR_SIZE] or everyone[:POPULAR_SIZE]
        out.colour_facets = sorted(
            {
                f
                for f in (colours.colour_family(p.color_name) for p in pool)
                if f in colours.NEUTRALS or f in colours.ACCENTS
            }
        )
    ids = [s.product.id for s in (out.results + out.for_you + out.deals + out.popular)]
    if ids:
        out.wishlisted = set(
            db.scalars(
                select(WishlistItem.product_id).where(
                    WishlistItem.user_id == user.id, WishlistItem.product_id.in_(ids)
                )
            ).all()
        )
    return out
