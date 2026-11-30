"""Today's "Shop the look": up to three catalog products for the day, and
why they were picked — no AI call, from the products' tags.

In order, until three are picked:

1. **The look** (starter mode): up to three pieces of today's starter
   outfit, picked at random (stable for the day) — the outfit is the thing
   to shop, and nothing else is added. With no look yet, the weather /
   occasion picks (4) stand in.
2. **Missing** (own wardrobe): what today's look lacks —
   - the roles today's plan couldn't be styled without (`missing_roles`,
     e.g. a top for a formal event), or
   - what today's weather calls for that the generated look doesn't have:
     rain or cold and no outer layer → a rain-ready / warm outer layer.
3. **Pairs** (own wardrobe): what goes with the look — an outer layer (not
   on a hot day; warm enough for the cold, rain-ready for the rain; a closer
   match when the look already has one), an accessory, shoes — one of each
   in turn, in the look's formality and colours that go with its pieces.
4. **Related**: products for today's weather (`weather_needs`: rain → rain
   wear, sun → caps and hats, cold → coats, beanies, scarves, heat → light
   pieces); with no particular weather, accessories for today's occasion;
   else anything.

"Today's look" is the first look shown. Picks for it rank by how well they
go with it (formality, then colour — neutrals and the look's own colours go
with anything; a second accent colour doesn't), then occasion and weather;
everywhere else by occasion and weather. Ties are broken by a per-user,
per-day shuffle, so the row changes day to day but not between opens.

The row is only ever about today's look — the wardrobe's general gaps are
Today's separate "Fill a gap" card (wardrobe mode only).

`kind` says which rule picked the first product; the client shows the
matching heading.
"""
from __future__ import annotations

import hashlib
from collections import Counter
from dataclasses import dataclass
from datetime import date
from typing import Iterable, Optional, Protocol
from uuid import UUID

from sqlalchemy.orm import Session

from app.core.localtime import user_today
from app.db.models import Product, User
from app.schemas.outfit import OutfitItem, payload_to_outfit_items
from app.services import catalog_service, colours, outfit_service

MAX_PICKS = 3

# What Today's weather calls for. Feels-like thresholds in °C.
_COLD_AT_OR_BELOW = 10.0
_HEAT_AT_OR_ABOVE = 26.0
_SUN_AT_OR_ABOVE = 16.0

_TITLES = {
    "look": "Shop today's look",
    "missing": "To complete today's look",
    "pairs": "Pairs with today's look",
    "rain": "For today's rain",
    "sun": "For the sun today",
    "cold": "For the cold today",
    "heat": "For the heat today",
    "occasion": "To finish the look",
    "picks": "Picked for you",
}


class _Weather(Protocol):
    condition: str
    feels_like_c: float


def weather_needs(weather: Optional[_Weather]) -> list[str]:
    """The weather tags today calls for, most pressing first (rain before
    cold before sun before heat); [] for mild, unremarkable weather or none
    known."""
    if weather is None:
        return []
    condition = (weather.condition or "").lower()
    feels = weather.feels_like_c
    needs: list[str] = []
    if condition in ("rain", "thunderstorm"):
        needs.append("rain")
    if condition == "snow" or feels <= _COLD_AT_OR_BELOW:
        needs.append("cold")
    if condition == "clear" and feels >= _SUN_AT_OR_ABOVE:
        needs.append("sun")
    if feels >= _HEAT_AT_OR_ABOVE:
        needs.append("heat")
    return needs


@dataclass(frozen=True)
class TodayShop:
    kind: str  # look | missing | pairs | rain | sun | cold | heat | occasion | picks
    title: str
    products: list[Product]


# ---------------------------------------------------------------------------
# How well a product goes with today's look
# ---------------------------------------------------------------------------

# Colour families: app/services/colours.py.
_NEUTRALS = colours.NEUTRALS
_FORMALITY_RANK = {"casual": 0, "smart_casual": 1, "formal": 2}
_WARM_ENOUGH = ("mid", "heavy")


_colour_family = colours.colour_family


@dataclass(frozen=True)
class _Look:
    """Today's first look, as what a pick has to go with."""

    roles: frozenset[str]
    formality: Optional[str]  # the look's most common formality
    colours: frozenset[str]  # colour families of its pieces

    @classmethod
    def of(cls, items: list[OutfitItem]) -> "_Look":
        formalities = Counter(i.formality for i in items if i.formality in _FORMALITY_RANK)
        return cls(
            roles=frozenset(
                catalog_service.ROLE_BY_CATEGORY.get(i.category, i.category) for i in items
            ),
            formality=formalities.most_common(1)[0][0] if formalities else None,
            colours=frozenset(
                f for f in (_colour_family(i.color_name) for i in items) if f is not None
            ),
        )

    def formality_fit(self, product: Product) -> int:
        """2 same formality, 1 one step off (or unknown), 0 two steps off."""
        if self.formality is None or product.formality not in _FORMALITY_RANK:
            return 1
        return 2 - abs(_FORMALITY_RANK[self.formality] - _FORMALITY_RANK[product.formality])

    def colour_fit(self, product: Product) -> int:
        """2 a neutral or one of the look's colours, 1 an accent on an
        all-neutral look (or unknown), 0 a second accent."""
        family = _colour_family(product.color_name)
        if family is None:
            return 1
        if family in _NEUTRALS or family in self.colours:
            return 2
        return 0 if self.colours - set(_NEUTRALS) else 1


def _daily_order(user: User, day: date, product: Product) -> str:
    return hashlib.sha256(f"{user.id}:{day.isoformat()}:{product.id}".encode()).hexdigest()


def _ranked(
    products: Iterable[Product],
    *,
    user: User,
    day: date,
    occasion: Optional[str],
    needs: list[str],
) -> list[Product]:
    """Best for today first: suits the occasion (x2), matches the weather;
    then the day's shuffle."""

    def score(p: Product) -> int:
        fits_occasion = occasion is not None and occasion in (p.occasions or [])
        return 2 * fits_occasion + len(set(p.weather or []) & set(needs))

    return sorted(products, key=lambda p: (-score(p), _daily_order(user, day, p)))


def _round_robin(groups: list[list[Product]], *, taken: set[UUID], limit: int) -> list[Product]:
    """One from each group in turn, skipping ones already picked."""
    picked: list[Product] = []
    queues = [list(g) for g in groups]
    while len(picked) < limit and any(queues):
        for queue in queues:
            while queue and queue[0].id in taken:
                queue.pop(0)
            if queue and len(picked) < limit:
                p = queue.pop(0)
                picked.append(p)
                taken.add(p.id)
    return picked


def today_picks(db: Session, *, user: User, weather: Optional[_Weather]) -> TodayShop:
    state = outfit_service.today_outfits_state(db, user=user)
    occasion = state.styling.occasion if state.styling else None
    needs = weather_needs(weather)
    day = user_today(user)
    # Recommendations keep to the user's budget when they asked; the starter
    # look's own pieces (below) don't — they are the outfit.
    pool = catalog_service.within_budget(user, catalog_service.tagged_products(db, user=user))

    def ranked(products: Iterable[Product]) -> list[Product]:
        return _ranked(products, user=user, day=day, occasion=occasion, needs=needs)

    picks: list[Product] = []
    taken: set[UUID] = set()
    kind: Optional[str] = None

    if state.mode == outfit_service.MODE_STARTER:
        # 1. Starter mode: today's look is the thing to shop — up to three of
        # its pieces, picked at random (stable for the day). Nothing else:
        # what the starter look lacks is the affiliate catalog's to fill.
        # By id, not from the tagged pool: a piece of the look is shoppable
        # whether or not the catalog has tagged it yet — while the feed
        # still carries it.
        ids = list(
            dict.fromkeys(
                item.product_id
                for outfit in state.outfits
                for item in payload_to_outfit_items(outfit.items)
                if item.product_id
            )
        )
        pieces = [
            p for p in (db.get(Product, i) for i in ids) if p is not None and p.is_active
        ]
        picks = sorted(pieces, key=lambda p: _daily_order(user, day, p))[:MAX_PICKS]
        taken.update(p.id for p in picks)
        if picks:
            kind = "look"
            if len(picks) < MAX_PICKS and state.outfits:
                # A two-piece look (a dress and shoes): the last slot goes
                # to what pairs with it — a layer, an accessory.
                look = _Look.of(payload_to_outfit_items(state.outfits[0].items))
                groups = [
                    _for_look(g, look=look, user=user, day=day, occasion=occasion, needs=needs)
                    for g in _pairings(pool, look, needs, outer=True)
                ]
                picks.extend(
                    _round_robin(groups, taken=taken, limit=MAX_PICKS - len(picks))
                )
    else:
        look = (
            _Look.of(payload_to_outfit_items(state.outfits[0].items))
            if state.outfits
            else None
        )

        def for_look(products: Iterable[Product]) -> list[Product]:
            return _for_look(
                products, look=look, user=user, day=day, occasion=occasion, needs=needs
            )

        # Stages in order, one piece per kind in each; each fills what's left
        # of the row, and `kind` is the first that picked something.
        stages: list[tuple[str, list[list[Product]]]] = []
        if not state.wardrobe_ready and state.missing_roles:
            # 2a. Today's plan couldn't be styled without these.
            stages.append(
                ("missing", [ranked(p for p in pool if p.role == role) for role in state.missing_roles])
            )
        elif look is not None:
            # 2b. The look lacks what today's weather calls for.
            weather_groups = _weather_gaps(pool, look, needs)
            if weather_groups:
                stages.append(("missing", [for_look(g) for g in weather_groups]))
            # 3. What goes with the look: an outer layer (unless 2b already
            # brought one), an accessory, shoes.
            stages.append(
                (
                    "pairs",
                    [
                        for_look(g)
                        for g in _pairings(pool, look, needs, outer=not weather_groups)
                    ],
                )
            )
        for stage_kind, groups in stages:
            # One piece per kind: the row shows a coat and what goes with it,
            # not three coats.
            room = min(MAX_PICKS - len(picks), len(groups))
            more = _round_robin(groups, taken=taken, limit=room)
            picks.extend(more)
            if more and kind is None:
                kind = stage_kind

    # 4. Related: today's weather, else the occasion's accessories, else anything.
    if len(picks) < MAX_PICKS:
        related_kind, related = _related(pool, needs=needs, occasion=occasion)
        more = [p for p in ranked(related) if p.id not in taken][: MAX_PICKS - len(picks)]
        picks.extend(more)
        taken.update(p.id for p in more)
        if kind is None:
            kind = related_kind if more else "picks"
    # 5. Never leave a slot empty: the best of the rest of the catalog (only
    # a few pieces suit today's rain, say).
    if len(picks) < MAX_PICKS:
        picks.extend(
            [p for p in ranked(pool) if p.id not in taken][: MAX_PICKS - len(picks)]
        )
    kind = kind or "picks"
    return TodayShop(kind=kind, title=_TITLES[kind], products=picks)


def _related(
    pool: list[Product], *, needs: list[str], occasion: Optional[str]
) -> tuple[str, list[Product]]:
    for need in needs:
        matching = [p for p in pool if need in (p.weather or [])]
        if matching:
            return need, matching
    if occasion is not None:
        accessories = [
            p for p in pool if p.role == "accessory" and occasion in (p.occasions or [])
        ]
        if accessories:
            return "occasion", accessories
    return "picks", list(pool)


def _weather_gaps(pool: list[Product], look: _Look, needs: list[str]) -> list[list[Product]]:
    """What today's weather calls for that the look doesn't have: an outer
    layer that's rain-ready (rain) or warm enough (cold)."""
    if "outerwear" in look.roles:
        return []
    groups: list[list[Product]] = []
    if "rain" in needs:
        rain_ready = [p for p in pool if "rain" in (p.weather or [])]
        if rain_ready:
            groups.append(rain_ready)
    if "cold" in needs:
        warm = [p for p in pool if p.role == "outerwear" and p.warmth in _WARM_ENOUGH]
        if warm:
            groups.append(warm)
    return groups


def _pairings(
    pool: list[Product], look: _Look, needs: list[str], *, outer: bool
) -> list[list[Product]]:
    """What goes with the look, one group per kind — an outer layer, an
    accessory, shoes — each in the look's formality (or one step off) and
    colours that don't clash with it.

    The outer layer: none on a hot day; warm enough for the cold, rain-ready
    for the rain; when the look already has one, only a closer match (same
    formality, a colour that goes) is worth suggesting."""

    def goes_with(p: Product) -> bool:
        return look.formality_fit(p) >= 1 and look.colour_fit(p) >= 1

    groups: list[list[Product]] = []
    if outer and "heat" not in needs:
        has_outer = "outerwear" in look.roles
        groups.append(
            [
                p
                for p in pool
                if p.role == "outerwear"
                and goes_with(p)
                and ("cold" not in needs or p.warmth in _WARM_ENOUGH)
                and ("rain" not in needs or "rain" in (p.weather or []))
                and (
                    not has_outer
                    or (look.formality_fit(p) == 2 and look.colour_fit(p) == 2)
                )
            ]
        )
    groups.append([p for p in pool if p.role == "accessory" and goes_with(p)])
    groups.append([p for p in pool if p.role == "shoes" and goes_with(p)])
    return [g for g in groups if g]


def _for_look(
    products: Iterable[Product],
    *,
    look: Optional[_Look],
    user: User,
    day: date,
    occasion: Optional[str],
    needs: list[str],
) -> list[Product]:
    """Best with today's look first: formality, then colour, then the
    occasion and weather; then the day's shuffle."""

    def score(p: Product) -> tuple[int, int, int]:
        fits_occasion = occasion is not None and occasion in (p.occasions or [])
        tags = 2 * fits_occasion + len(set(p.weather or []) & set(needs))
        if look is None:
            return (0, 0, tags)
        return (look.formality_fit(p), look.colour_fit(p), tags)

    return sorted(
        products,
        key=lambda p: (tuple(-x for x in score(p)), _daily_order(user, day, p)),
    )
