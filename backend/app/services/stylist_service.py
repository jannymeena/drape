"""The Stylist tab (handoff/Stylist_Tab).

- Chat: AIProvider.chat with the conversation so far, the user's profile,
  their own wardrobe (numbered) and the weather. An answer carries outfits
  built from the user's own pieces ("what should I wear") and/or looks of
  real shop products ("what should I buy") — the AI decides — plus a few
  short follow-ups ("Make it dressier"). A question can carry a photo.
  Counts against the weekly advisor limit (25 free).
- Wear This / Save: a chat outfit becomes a real outfit the moment the user
  wears or saves it (history, favourites).
- Buy or Skip: a photo, or a product link whose page we read, judged against
  the user's wardrobe -> buy / don't buy. Weekly limit (5 free).
- Gap Analyzer: wardrobe versatility score, the categories worth filling
  (with a shop photo and the outfits each would unlock) and what they
  already have plenty of. Deterministic — no AI spend. Free users see the
  top gap.
- Home: what the stylist knows, prompts to try, today's tip, allowances.
"""
from __future__ import annotations

import base64
import json
import re
from datetime import date
from typing import Optional
from uuid import UUID

import structlog
from sqlalchemy import or_, select
from sqlalchemy.orm import Session

from app.db.models import (
    AdvisorConversation,
    BuyDontBuyResult,
    Outfit,
    Product,
    User,
    WardrobeItem,
    WishlistItem,
)
from app.schemas.outfit import WeatherContext
from app.services import (
    catalog_service,
    colours,
    measurements_service,
    outfit_service,
    shop_service,
    stylist_prompt,
    trend_service,
    usage_service,
)
from app.services.providers.ai.base import AIProvider
from app.services.providers.link_preview.base import LinkPreview

_log = structlog.get_logger("stylist")

MAX_QUESTION_LEN = 500


class StylistError(Exception):
    """Domain-level stylist failure. Routes translate to 4xx."""

    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code


def _extract_json(text: str) -> Optional[dict]:
    m = re.search(r"\{.*\}", text, re.S)
    if not m:
        return None
    try:
        parsed = json.loads(m.group(0))
    except json.JSONDecodeError:
        return None
    return parsed if isinstance(parsed, dict) else None


def _owned(db: Session, *, user: User, limit: Optional[int] = None) -> list[WardrobeItem]:
    """The user's own pieces, newest first (starter stand-ins aren't theirs)."""
    q = (
        select(WardrobeItem)
        .where(
            WardrobeItem.user_id == user.id,
            WardrobeItem.is_starter_wardrobe.is_(False),
        )
        .order_by(WardrobeItem.created_at.desc(), WardrobeItem.id)
    )
    if limit:
        q = q.limit(limit)
    return list(db.scalars(q).all())


def _catalog_for(db: Session, *, user: User) -> list[Product]:
    return catalog_service.within_budget(user, list(
        db.scalars(
            select(Product).where(
                Product.is_active.is_(True),
                or_(
                    Product.gender.in_(catalog_service.genders_for(user)),
                    Product.gender.is_(None),
                ),
            )
        ).all()
    ))


# ---------------------------------------------------------------------------
# Chat
# ---------------------------------------------------------------------------

_PERSONA = (
    "You are Zoura's personal stylist, chatting with the user. Answer warmly in "
    "2-4 sentences, in the second person.\n"
    "- When they ask what to wear or how to style something, put together up "
    "to 3 outfits from THEIR OWN wardrobe below, naming pieces by their number "
    "(#n). Each outfit is a complete look: a top and a bottom, or a dress; "
    "shoes; and a layer or accessory when the weather or occasion calls for "
    "it (2-5 pieces). Dress for the weather you're given.\n"
    "- When they ask what to buy, or what's missing, suggest up to 3 looks to "
    "buy; each look has 2-4 pieces and one short note tying it to something "
    "they own. Never suggest buying what they already own. Only describe "
    "pieces the shop carries: use the shop's vocabulary below in keywords.\n"
    "- Give outfits, looks, both or neither — whatever answers the question. "
    "If their wardrobe can't make a complete outfit, say so and suggest looks.\n"
    "- If they send a photo, it's a piece they're asking about: say how it "
    "would work with what they own.\n"
    "- Offer 2-4 follow-ups: short refinements they might tap next (at most "
    "4 words each, e.g. \"Make it dressier\", \"Swap the shoes\", \"Add a layer\")."
)

_FORMAT = (
    "Respond with ONLY a JSON object — no prose, no markdown, no code fences:\n"
    '{"reply": "...", '
    '"outfits": [{"name": "Tailored Camel & Knit", "tag": "Dinner casual", '
    '"occasion": "casual", "note": "Classic warmth with a relaxed silhouette", '
    '"items": [3, 7, 12, 20]}], '
    '"looks": [{"name": "Classic Guest", "note": "...", '
    '"pieces": [{"category": "tops|bottoms|dresses|outerwear|shoes|accessories", '
    '"color": "burgundy", "formality": "casual|smart_casual|formal", '
    '"keywords": ["satin", "midi", "dress"]}]}], '
    '"follow_ups": ["Make it dressier", "Swap the shoes"]}\n'
    "`occasion` is one of: work, casual, date_night, gym, beach, brunch, "
    "wedding_guest, night_out, interview, travel, other. `items` are the "
    "wardrobe numbers."
)

# Wardrobe lines sent to the AI; enough to know what they own, bounded cost.
_MAX_WARDROBE_LINES = 60
# Prior messages replayed on a follow-up (5 turns).
_MAX_HISTORY = 10
_MAX_LOOKS = 3
_MAX_PIECES = 4
_MAX_OUTFITS = 3
_MAX_OUTFIT_ITEMS = 5
_MAX_FOLLOW_UPS = 4

_CATEGORY_ALIASES = {
    **{role: cat for cat, role in catalog_service.ROLE_BY_CATEGORY.items()},
    "top": "tops",
    "bottom": "bottoms",
    "dress": "dresses",
    "shoe": "shoes",
    "footwear": "shoes",
    "accessory": "accessories",
    "jacket": "outerwear",
    "coat": "outerwear",
}

_WORD_RE = re.compile(r"[a-z]+")

# Words in product names that say nothing about the piece itself.
_VOCAB_STOPWORDS = frozenset(
    "women womens men mens with and the for in of size plus petite tall "
    "maternity pack set new".split()
)
_VOCAB_PER_CATEGORY = 30


def _shop_vocabulary(products: list[Product]) -> str:
    """Most common descriptive words per category across the products this
    user can be shown, so the AI describes pieces the catalog can match
    (no "saree" when the shop has none)."""
    counts: dict[str, dict[str, int]] = {}
    for p in products:
        brand = set(_WORD_RE.findall(p.brand.lower()))
        words = set(_WORD_RE.findall(catalog_service.display_name(p).lower()))
        bucket = counts.setdefault(p.category, {})
        for w in words - brand - _VOCAB_STOPWORDS:
            if len(w) > 2:
                bucket[w] = bucket.get(w, 0) + 1
    lines = []
    for cat in sorted(counts):
        top = sorted(counts[cat], key=lambda w: (-counts[cat][w], w))[:_VOCAB_PER_CATEGORY]
        lines.append(f"- {cat}: {', '.join(top)}")
    return "\n".join(lines) if lines else "- (the shop is empty right now)"


def _system(
    db: Session, *, user: User, catalog: list[Product], owned: list[WardrobeItem]
) -> str:
    """Persona + format + who the user is and what they own. Stable across a
    conversation's turns, so it's sent as a cacheable system prefix."""
    trends = trend_service.prompt_block(
        trend_service.briefs_for(db, shopping_style=user.shopping_style)
    )
    # Personalization off: general advice — only who they shop for.
    personal = user.personalize
    about = stylist_prompt.about_the_user(
        shopping_style=user.shopping_style,
        age_range=user.age_range if personal else None,
        style_goals=user.style_goals if personal else None,
        style_profile=user.style_profile if personal else None,
        body_analysis=(user.profile.body_analysis if user.profile else None) if personal else None,
        fit=measurements_service.fit_profile_for_user(db, user=user) if personal else None,
    )
    if owned:
        lines = "\n".join(
            f"#{n} {i.name} ["
            + " | ".join(d for d in (i.category, i.subcategory, i.color_name, i.formality) if d)
            + "]"
            for n, i in enumerate(owned, start=1)
        )
        wardrobe = f"The user's own wardrobe ({len(owned)} items):\n{lines}"
    else:
        wardrobe = "The user hasn't added their own clothes yet, so no outfits — suggest looks."
    return (
        f"{_PERSONA}\n\n{stylist_prompt.STYLIST_EXPERTISE}\n"
        + (f"{trends}\n" if trends else "")
        + f"{_FORMAT}\n\n"
        f"About the user:\n{about}\n{wardrobe}\n\n"
        f"The shop's vocabulary (what it carries, by category):\n"
        f"{_shop_vocabulary(catalog)}"
    )


def _history_for_ai(messages: list[dict]) -> list[dict[str, str]]:
    """Prior turns as plain chat messages. Assistant turns carry a one-line
    recap of what was shown so "make it dressier" / "anything cheaper?" have
    something to refer to. Photos aren't replayed."""
    out: list[dict[str, str]] = []
    for m in messages[-_MAX_HISTORY:]:
        content = m.get("content", "")
        if m.get("role") == "user" and m.get("photo"):
            content = f"[sent a photo of a piece] {content}"
        if m.get("role") == "assistant":
            if m.get("outfits"):
                recap = "; ".join(
                    f"{o['name']} ({', '.join(it['name'] for it in o['items'])})"
                    for o in m["outfits"]
                )
                content = f"{content}\n[Outfits shown: {recap}]"
            if m.get("looks"):
                recap = "; ".join(
                    f"{look['name']} (~${look['total_price_cents'] / 100:.0f}: "
                    + ", ".join(
                        f"{it['name']} ${it['price_cents'] / 100:.0f}" for it in look["items"]
                    )
                    + ")"
                    for look in m["looks"]
                )
                content = f"{content}\n[Looks shown: {recap}]"
        out.append({"role": m.get("role", "user"), "content": content})
    return out


def _piece_score(
    product: Product, *, color: str, formality: str, keywords: list[str]
) -> Optional[int]:
    """Relevance of a product to a described piece, or None when it doesn't
    qualify: it needs a keyword hit, or a colour hit plus matching formality,
    and a casual product never fills a formal piece. A piece with no
    qualifying product is left out rather than filled with something random."""
    if formality == "formal" and product.formality == "casual":
        return None
    words = set(_WORD_RE.findall(product.name.lower()))
    hits = sum(1 for k in keywords if k in words)
    color_hit = bool(color) and (
        color in (product.color_name or "").lower() or color in words
    )
    formality_hit = bool(formality) and product.formality == formality
    if not hits and not (color_hit and formality_hit):
        return None
    return 2 * hits + (3 if color_hit else 0) + (1 if formality_hit else 0)


def _match_looks(raw_looks: list, *, catalog: list[Product]) -> list[dict]:
    """Turn the AI's described looks into real products: per piece, the
    best-scoring qualifying product in that category (see `_piece_score`;
    cheaper wins ties), never repeating a product in one answer. Looks that
    end up with no products are dropped."""
    by_category: dict[str, list[Product]] = {}
    for p in catalog:
        by_category.setdefault(p.category, []).append(p)
    used: set[UUID] = set()
    looks: list[dict] = []
    for raw in raw_looks[:_MAX_LOOKS]:
        if not isinstance(raw, dict):
            continue
        items: list[dict] = []
        for piece in (raw.get("pieces") or [])[:_MAX_PIECES]:
            if not isinstance(piece, dict):
                continue
            cat = str(piece.get("category", "")).strip().lower()
            cat = cat if cat in catalog_service.ROLE_BY_CATEGORY else _CATEGORY_ALIASES.get(cat)
            if cat is None:
                continue
            color = str(piece.get("color") or "").strip().lower()
            formality = str(piece.get("formality") or "").strip().lower()
            keywords = [
                w
                for k in (piece.get("keywords") or [])
                if isinstance(k, str)
                for w in _WORD_RE.findall(k.lower())
                if len(w) > 2
            ]
            scored = [
                (score, -p.price_cents, p)
                for p in by_category.get(cat, [])
                if p.id not in used
                and (score := _piece_score(
                    p, color=color, formality=formality, keywords=keywords
                )) is not None
            ]
            if not scored:
                continue
            best = max(scored, key=lambda t: (t[0], t[1]))[2]
            used.add(best.id)
            items.append(
                {
                    "product_id": str(best.id),
                    "name": catalog_service.display_name(best),
                    "brand": best.brand,
                    "category": best.category,
                    "price_cents": best.price_cents,
                    "currency": best.currency,
                    "image_url": best.image_url,
                    "product_url": best.product_url,
                    "retailer": best.retailer,
                }
            )
        if items:
            looks.append(
                {
                    "name": str(raw.get("name") or f"Look {len(looks) + 1}")[:80],
                    "note": str(raw.get("note") or "")[:300],
                    "items": items,
                    "total_price_cents": sum(i["price_cents"] for i in items),
                }
            )
    return looks


def _item_snapshot(i: WardrobeItem) -> dict:
    return {
        "item_id": str(i.id),
        "name": i.name,
        "category": i.category,
        "subcategory": i.subcategory,
        "image_url": i.cutout_url or i.primary_image_url,
    }


def _match_outfits(raw_outfits: list, *, owned: list[WardrobeItem]) -> list[dict]:
    """The AI's outfits as the user's real pieces (by wardrobe number). An
    outfit needs at least two of their pieces; unknown numbers are dropped."""
    outfits: list[dict] = []
    for raw in raw_outfits[:_MAX_OUTFITS]:
        if not isinstance(raw, dict):
            continue
        seen: set[int] = set()
        items: list[WardrobeItem] = []
        for n in raw.get("items") or []:
            try:
                k = int(str(n).lstrip("#"))
            except (TypeError, ValueError):
                continue
            if 1 <= k <= len(owned) and k not in seen:
                seen.add(k)
                items.append(owned[k - 1])
        items = items[:_MAX_OUTFIT_ITEMS]
        if len(items) < 2:
            continue
        occasion = str(raw.get("occasion") or "other").strip().lower()
        outfits.append(
            {
                "name": str(raw.get("name") or f"Outfit {len(outfits) + 1}")[:80],
                "tag": str(raw.get("tag") or "")[:40] or None,
                "occasion": occasion,
                "note": str(raw.get("note") or "")[:300],
                "items": [_item_snapshot(i) for i in items],
                "outfit_id": None,
                "saved": False,
                "worn": False,
            }
        )
    return outfits


def _follow_ups(raw) -> list[str]:
    if not isinstance(raw, list):
        return []
    out = []
    for f in raw:
        text = str(f).strip() if isinstance(f, str) else ""
        if text and len(text) <= 40 and text not in out:
            out.append(text)
    return out[:_MAX_FOLLOW_UPS]


def _weather_line(w: Optional[WeatherContext]) -> Optional[str]:
    if w is None:
        return None
    return f"{round(w.temp_c)}°C, {w.condition.lower()}"


async def ask(
    db: Session,
    *,
    user: User,
    ai: AIProvider,
    question: str,
    conversation_id: Optional[UUID] = None,
    weather: Optional[WeatherContext] = None,
    photo: Optional[tuple[bytes, str]] = None,
) -> AdvisorConversation:
    """One chat turn. Counts 1 against the weekly advisor limit once the
    answer is in (429 via UsageError before any AI spend when none are left;
    a failed AI call uses nothing)."""
    if conversation_id is not None:
        convo = get_conversation(db, user=user, conversation_id=conversation_id)
    else:
        convo = AdvisorConversation(user_id=user.id, title=question[:200], messages=[])
    usage_service.ensure_available(db, user=user, resource="advisor")

    catalog = _catalog_for(db, user=user)
    owned = _owned(db, user=user, limit=_MAX_WARDROBE_LINES)
    weather_line = _weather_line(weather)
    turn_text = question if not weather_line else f"{question}\n\n(Weather where I am now: {weather_line}.)"
    turn: dict = {"role": "user", "content": turn_text}
    if photo is not None:
        data, media_type = photo
        turn["content"] = [
            {
                "type": "image",
                "source": {
                    "type": "base64",
                    "media_type": media_type,
                    "data": base64.b64encode(data).decode(),
                },
            },
            {"type": "text", "text": turn_text},
        ]
    raw = await ai.chat(
        [*_history_for_ai(convo.messages), turn],
        system=_system(db, user=user, catalog=catalog, owned=owned),
        max_tokens=4096,  # headroom for adaptive thinking (counts toward max_tokens)
        cache_system=True,
    )
    parsed = _extract_json(raw) or {}
    reply = str(parsed.get("reply") or raw)[:2000]
    raw_looks = parsed.get("looks")
    looks = _match_looks(raw_looks, catalog=catalog) if isinstance(raw_looks, list) else []
    raw_outfits = parsed.get("outfits")
    outfits = _match_outfits(raw_outfits, owned=owned) if isinstance(raw_outfits, list) else []

    user_msg: dict = {"role": "user", "content": question}
    if photo is not None:
        user_msg["photo"] = True
    assistant: dict = {
        "role": "assistant",
        "content": reply,
        "outfits": outfits,
        "looks": looks,
        "follow_ups": _follow_ups(parsed.get("follow_ups")),
    }
    if weather is not None:
        assistant["weather"] = weather.model_dump(mode="json")
    usage_service.check_and_increment(db, user=user, resource="advisor")
    if conversation_id is None:
        db.add(convo)
    convo.messages = [*convo.messages, user_msg, assistant]
    db.commit()
    db.refresh(convo)
    _log.info(
        "stylist.chat.answered",
        user_id=str(user.id),
        conversation_id=str(convo.id),
        outfits=len(outfits),
        looks=len(looks),
        photo=photo is not None,
    )
    return convo


def get_conversation(
    db: Session, *, user: User, conversation_id: UUID
) -> AdvisorConversation:
    convo = db.get(AdvisorConversation, conversation_id)
    if convo is None or convo.user_id != user.id:
        raise StylistError("not_found", "Conversation not found")
    return convo


def history(db: Session, *, user: User) -> list[AdvisorConversation]:
    return list(
        db.scalars(
            select(AdvisorConversation)
            .where(AdvisorConversation.user_id == user.id)
            .order_by(AdvisorConversation.updated_at.desc())
            .limit(20)
        ).all()
    )


def _assistant_message(convo: AdvisorConversation, index: int) -> dict:
    messages = convo.messages or []
    if not 0 <= index < len(messages) or messages[index].get("role") != "assistant":
        raise StylistError("not_found", "Message not found")
    return messages[index]


def set_feedback(
    db: Session, *, user: User, conversation_id: UUID, index: int, value: Optional[str]
) -> AdvisorConversation:
    """Helpful / not helpful on an answer (None clears it)."""
    convo = get_conversation(db, user=user, conversation_id=conversation_id)
    _assistant_message(convo, index)
    convo.messages = [
        ({**m, "feedback": value} if n == index else m)
        for n, m in enumerate(convo.messages)
    ]
    db.commit()
    db.refresh(convo)
    _log.info("stylist.chat.feedback", user_id=str(user.id), value=value)
    return convo


def _keep_outfit(
    db: Session, *, user: User, convo: AdvisorConversation, index: int, outfit_index: int
) -> tuple[Outfit, dict]:
    """The chat outfit as a real Outfit row, made on first use."""
    message = _assistant_message(convo, index)
    outfits = message.get("outfits") or []
    if not 0 <= outfit_index < len(outfits):
        raise StylistError("not_found", "Outfit not found")
    snap = outfits[outfit_index]
    if snap.get("outfit_id"):
        existing = db.get(Outfit, UUID(snap["outfit_id"]))
        if existing is not None and existing.user_id == user.id:
            return existing, snap
    ids = [UUID(it["item_id"]) for it in snap["items"]]
    rows = {
        i.id: i
        for i in db.scalars(
            select(WardrobeItem).where(
                WardrobeItem.user_id == user.id, WardrobeItem.id.in_(ids)
            )
        ).all()
    }
    items = [rows[i] for i in ids if i in rows]
    if len(items) < 2:
        raise StylistError("gone", "Some of these pieces are no longer in your wardrobe.")
    outfit = outfit_service.save_stylist_outfit(
        db,
        user=user,
        items=items,
        occasion=snap.get("occasion") or "other",
        reasoning=snap.get("note"),
    )
    return outfit, snap


def _update_outfit_snapshot(
    db: Session, convo: AdvisorConversation, index: int, outfit_index: int, **changes
) -> None:
    messages = list(convo.messages)
    message = dict(messages[index])
    outfits = [dict(o) for o in message.get("outfits") or []]
    outfits[outfit_index].update(changes)
    message["outfits"] = outfits
    messages[index] = message
    convo.messages = messages
    db.commit()
    db.refresh(convo)


def wear_outfit(
    db: Session, *, user: User, conversation_id: UUID, index: int, outfit_index: int
):
    """"Wear This": logs the outfit as worn today (streak, wear counts)."""
    convo = get_conversation(db, user=user, conversation_id=conversation_id)
    outfit, _ = _keep_outfit(db, user=user, convo=convo, index=index, outfit_index=outfit_index)
    logged, toast, streak = outfit_service.log_outfit(db, user=user, outfit_id=outfit.id)
    _update_outfit_snapshot(
        db, convo, index, outfit_index, outfit_id=str(outfit.id), worn=True
    )
    return convo, logged, toast, streak


def save_outfit(
    db: Session, *, user: User, conversation_id: UUID, index: int, outfit_index: int
) -> tuple[AdvisorConversation, Outfit]:
    """Save ↔ unsave the outfit to the user's favourites."""
    convo = get_conversation(db, user=user, conversation_id=conversation_id)
    outfit, _ = _keep_outfit(db, user=user, convo=convo, index=index, outfit_index=outfit_index)
    outfit = outfit_service.toggle_favorite(db, user=user, outfit_id=outfit.id)
    _update_outfit_snapshot(
        db, convo, index, outfit_index, outfit_id=str(outfit.id), saved=outfit.is_favorite
    )
    return convo, outfit


# ---------------------------------------------------------------------------
# Buy or Skip
# ---------------------------------------------------------------------------

_BDB_PROMPT = (
    "You are Zoura's purchase advisor. The user is considering buying the "
    "garment in this image{name}. Judge it against what they already own "
    "(below): would it pair with several of their pieces, does it duplicate "
    "something they have, is it good value for how often they'd wear it, and "
    "is it a fit risk? Reply with ONLY JSON: "
    '{{"verdict": "buy"|"dont_buy", "score": 0-100, '
    '"fit_reason": "...", "value_reason": "...", "gap_reason": "..."}}\n'
    "Each reason is one short sentence. gap_reason says what it pairs with "
    "or duplicates in their wardrobe.\n\n{wardrobe}"
)


def _wardrobe_summary(owned: list[WardrobeItem]) -> str:
    if not owned:
        return "They haven't added their own clothes yet — judge against a typical versatile wardrobe."
    lines = "\n".join(
        "- " + " | ".join(d for d in (i.category, i.subcategory, i.color_name, i.formality) if d)
        for i in owned
    )
    return f"Their wardrobe ({len(owned)} pieces):\n{lines}"


async def _judge(
    db: Session,
    *,
    user: User,
    ai: AIProvider,
    image_bytes: bytes,
    media_type: str,
    product_name: Optional[str],
    **extra,
) -> BuyDontBuyResult:
    usage_service.ensure_available(db, user=user, resource="buy_dont_buy")
    owned = _owned(db, user=user, limit=_MAX_WARDROBE_LINES)
    prompt = _BDB_PROMPT.format(
        name=f" ({product_name})" if product_name else "",
        wardrobe=_wardrobe_summary(owned),
    )
    raw = await ai.analyze_image(image_bytes, prompt, media_type=media_type)
    parsed = _extract_json(raw) or {}
    verdict = parsed.get("verdict")
    if verdict not in ("buy", "dont_buy"):
        # Parse failure is recoverable: a neutral leaning-buy verdict beats a 500.
        verdict = "buy"
        parsed.setdefault("fit_reason", "We couldn't fully assess this item.")
    try:
        score = max(0, min(100, int(parsed.get("score", 50))))
    except (TypeError, ValueError):
        score = 50
    row = BuyDontBuyResult(
        user_id=user.id,
        product_name=(product_name or None) and product_name[:200],
        verdict=verdict,
        score=score,
        reasons={
            "fit": str(parsed.get("fit_reason", ""))[:500],
            "value": str(parsed.get("value_reason", ""))[:500],
            "gap": str(parsed.get("gap_reason", ""))[:500],
        },
        **extra,
    )
    # Counts once there's a verdict — a failed AI call uses nothing.
    usage_service.check_and_increment(db, user=user, resource="buy_dont_buy")
    db.add(row)
    db.commit()
    db.refresh(row)
    _log.info(
        "stylist.buy_check",
        user_id=str(user.id),
        source=row.source,
        verdict=verdict,
        score=score,
    )
    return row


async def buy_check(
    db: Session,
    *,
    user: User,
    ai: AIProvider,
    image_bytes: bytes,
    media_type: str,
    product_name: Optional[str] = None,
) -> BuyDontBuyResult:
    """A photo -> verdict. Counts 1 against the weekly limit once judged
    (none left: 429 before any AI spend); the photo isn't kept."""
    return await _judge(
        db,
        user=user,
        ai=ai,
        image_bytes=image_bytes,
        media_type=media_type,
        product_name=product_name,
        source="photo",
    )


def check_link_allowance(db: Session, *, user: User) -> None:
    """Raise before reading the page when the user has no checks left (the
    check itself counts once the page has been read)."""
    usage_service.ensure_available(db, user=user, resource="buy_dont_buy")


async def buy_check_link(
    db: Session, *, user: User, ai: AIProvider, preview: LinkPreview
) -> BuyDontBuyResult:
    """A product page (already read) -> verdict. A page we couldn't read
    never reaches here, so it never uses up a check."""
    return await _judge(
        db,
        user=user,
        ai=ai,
        image_bytes=preview.image_bytes,
        media_type=preview.media_type,
        product_name=preview.title,
        source="link",
        source_url=preview.url[:1000],
        image_url=preview.image_url[:1000],
        price_cents=preview.price_cents,
        currency=preview.currency,
        retailer=(preview.site_name or None) and preview.site_name[:120],
    )


def buy_check_history(db: Session, *, user: User) -> list[BuyDontBuyResult]:
    return list(
        db.scalars(
            select(BuyDontBuyResult)
            .where(BuyDontBuyResult.user_id == user.id)
            .order_by(BuyDontBuyResult.created_at.desc())
            .limit(20)
        ).all()
    )


# ---------------------------------------------------------------------------
# Gap Analyzer
# ---------------------------------------------------------------------------

# Below this many of their own pieces there's too little to find gaps in.
GAP_MIN_ITEMS = 10
_GAP_LABEL = {
    "tops": "Tops",
    "bottoms": "Bottoms",
    "shoes": "Footwear",
    "outerwear": "Outerwear",
}
_GAP_TITLE = {
    "tops": "A versatile top",
    "bottoms": "A neutral pair of trousers",
    "shoes": "A pair of everyday shoes",
    "outerwear": "A neutral tailored outer layer",
}
# What each gap's piece pairs with, in words, for "Pairs with 9 of your …".
_PARTNER_WORDS = {
    "tops": "trousers, skirts and shoes",
    "bottoms": "tops and shoes",
    "shoes": "tops and bottoms",
    "outerwear": "tops and bottoms",
}
# How much each category weighs in the versatility score.
_SCORE_WEIGHT = {"tops": 3, "bottoms": 3, "shoes": 2, "outerwear": 2}


def versatility(counts: dict[str, int], colour_families: int) -> int:
    """0-100: how far the wardrobe covers what most weeks need (80%) and how
    many colour families it mixes (20%)."""
    targets = shop_service.GAP_TARGETS
    total = sum(_SCORE_WEIGHT.get(c, 1) for c in targets)
    coverage = sum(
        _SCORE_WEIGHT.get(c, 1) * min(counts.get(c, 0) / t, 1.0)
        for c, t in targets.items()
        if t
    ) / total
    variety = min(colour_families / 6, 1.0)
    return round(100 * (0.8 * coverage + 0.2 * variety))


def _gap_photo(catalog: list[Product], category: str) -> Optional[str]:
    """A shop photo of the kind of piece that fills the gap — a neutral one
    when there is one."""
    pool = [p for p in catalog if p.category == category and p.image_url]
    if not pool:
        return None
    neutral = [p for p in pool if colours.is_neutral(colours.colour_family(p.color_name))]
    pick = sorted(neutral or pool, key=lambda p: (p.price_cents, str(p.id)))
    return pick[len(pick) // 2].image_url


def gap_analyzer(db: Session, *, user: User, is_pro: bool) -> dict:
    owned = _owned(db, user=user)
    counts: dict[str, int] = {}
    for i in owned:
        counts[i.category] = counts.get(i.category, 0) + 1
    families = {colours.colour_family(i.color_name) for i in owned} - {None}

    if len(owned) < GAP_MIN_ITEMS:
        missing = [
            _GAP_LABEL.get(c, c).lower()
            for c, t in shop_service.GAP_TARGETS.items()
            if counts.get(c, 0) < t
        ]
        return {
            "ready": False,
            "item_count": len(owned),
            "min_items": GAP_MIN_ITEMS,
            "needed_hint": ", ".join(missing),
            "samples": [
                {"label": _GAP_LABEL.get(i.category, i.category.title()), "image_url": i.cutout_url or i.primary_image_url}
                for i in owned[:4]
            ],
        }

    gaps = shop_service.gap_analysis(db, user=user)
    score = versatility(counts, len(families))
    after = dict(counts)
    for g in gaps[:3]:
        after[g["category"]] = after.get(g["category"], 0) + 1
    score_after = versatility(after, len(families))
    catalog = _catalog_for(db, user=user)

    out_gaps = []
    for g in gaps:
        cat = g["category"]
        partners = shop_service.COMBINES_WITH.get(cat, ())
        pairs = sum(counts.get(p, 0) for p in partners)
        priority = "high" if g["have"] == 0 or g["have"] * 2 < g["recommended"] else "medium"
        reason = (
            f"Pairs with {pairs} of your {_PARTNER_WORDS.get(cat, 'pieces')}, "
            f"and you have {g['have']} of the {g['recommended']} most weeks need."
            if pairs
            else g["reason"]
        )
        out_gaps.append(
            {
                "category": cat,
                "label": _GAP_LABEL.get(cat, cat.title()),
                "title": _GAP_TITLE.get(cat, f"Another {cat}"),
                "reason": reason,
                "priority": priority,
                "have": g["have"],
                "recommended": g["recommended"],
                "outfits_unlocked": g["outfits_unlocked"],
                "image_url": _gap_photo(catalog, cat),
            }
        )

    # "You already have plenty of": the kinds of piece they own 3+ of.
    kinds: dict[str, int] = {}
    for i in owned:
        kind = (i.subcategory or i.category or "").strip().replace("_", " ")
        if kind:
            key = kind[:1].upper() + kind[1:]
            kinds[key] = kinds.get(key, 0) + 1
    plenty = [
        {"label": k, "count": n}
        for k, n in sorted(kinds.items(), key=lambda kv: (-kv[1], kv[0]))
        if n >= 3
    ][:6]

    shown = out_gaps if is_pro else out_gaps[:1]
    return {
        "ready": True,
        "item_count": len(owned),
        "min_items": GAP_MIN_ITEMS,
        "score": score,
        "score_after": max(score_after, score),
        "key_pieces": min(len(gaps), 3),
        "gaps": shown,
        "hidden_gaps": len(out_gaps) - len(shown),
        "plenty": plenty,
    }


# ---------------------------------------------------------------------------
# Home
# ---------------------------------------------------------------------------

# Today's micro-tip: one per day, the same for everyone on a given day.
_TIPS = [
    ("The 70/30 Palette Balance", "Anchor with warm neutrals, layer one muted accent, and let texture do the rest."),
    ("One Anchor Piece", "Build each look around one hero piece and keep everything else quieter."),
    ("Shoes Set the Tone", "Swap trainers for loafers and the same outfit reads a notch dressier."),
    ("The Third Piece", "A jacket, cardigan or scarf turns a plain top and bottom into an outfit."),
    ("Tonal Dressing", "Head-to-toe shades of one colour look polished and make you look taller."),
    ("Proportion Play", "Pair a relaxed top with a slimmer bottom — or the other way round."),
    ("Texture Over Colour", "Knit, leather and denim together add depth without adding colours."),
    ("The Half Tuck", "A loose front tuck defines your waist without looking fussy."),
    ("Roll, Don't Fold", "Rolling sleeves to just below the elbow makes any shirt look intentional."),
    ("Repeat With Pride", "Rewearing favourites in new combinations is the sign of a working wardrobe."),
    ("Belt the Layer", "A belt over a long cardigan or coat gives it shape instantly."),
    ("Mind the Hem", "Cropped trousers love a low shoe; full-length ones love a slight heel."),
    ("Metal Match", "Keep jewellery, buckles and bag hardware in one metal for a pulled-together look."),
    ("Weather First", "Start from the forecast, then pick the piece you're most excited to wear."),
]

_PALETTE_LABEL = {
    "neutrals": "Neutral tones",
    "earth_tones": "Earth tones",
    "jewel_tones": "Jewel tones",
    "pastels": "Pastels",
    "black_white": "Black & white",
    "bold_bright": "Bold brights",
}

# Pieces worth building outfits around, best first.
_HERO_CATEGORIES = ("outerwear", "dresses", "shoes", "bottoms", "tops")


def _short(name: str) -> str:
    """A piece's name as people say it: "boohoo Camel Wool Coat | camel" ->
    "camel wool coat"."""
    n = name.split("|", 1)[0].strip()
    words = n.split()
    if len(words) > 4:
        n = " ".join(words[-3:])
    return n.lower()


def tip_for(day: date) -> dict:
    title, body = _TIPS[day.toordinal() % len(_TIPS)]
    return {"title": title, "body": body}


def home(db: Session, *, user: User, today: date) -> dict:
    owned = _owned(db, user=user)
    sp = user.style_profile or {}
    palettes = [p for p in sp.get("color_palettes") or [] if p in _PALETTE_LABEL]

    hero = None
    for cat in _HERO_CATEGORIES:
        hero = next((i for i in owned if i.category == cat), None)
        if hero:
            break
    wished = db.scalar(
        select(Product)
        .join(WishlistItem, WishlistItem.product_id == Product.id)
        .where(WishlistItem.user_id == user.id)
        .order_by(WishlistItem.created_at.desc())
        .limit(1)
    )
    prompts = [
        {"kind": "occasion", "text": "What should I wear to dinner on Friday?"},
        {
            "kind": "outfits",
            "text": f"Build me 3 outfits around my {_short(hero.name)}"
            if hero
            else "Build me 3 outfits for this week",
        },
        {"kind": "gaps", "text": "What's missing from my wardrobe?"},
        {
            "kind": "buy",
            "text": f"Is the {_short(catalog_service.display_name(wished))} worth buying?"
            if wished
            else "Is a camel coat worth buying?",
        },
    ]
    summary = usage_service.get_summary(db, user=user)
    return {
        "first_name": (user.display_name or "").split(" ", 1)[0] or None,
        "wardrobe_count": len(owned),
        "has_measurements": shop_service.measurements_complete(db, user_id=user.id),
        "palette": _PALETTE_LABEL[palettes[0]] if palettes else None,
        "prompts": prompts,
        "tip": tip_for(today),
        "chats": summary.advisor,
        "buy_checks": summary.buy_dont_buy,
        "is_pro": summary.subscription_tier != "free",
    }
