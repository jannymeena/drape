"""Stylist routes — chat (wardrobe outfits + shop looks, follow-ups, photo,
weather, Wear This / Save, feedback, weekly limit), Buy or Skip (photo and
link), Gap Analyzer, home."""
from __future__ import annotations

import io
import json

import pytest

from app.api.dependencies.providers import get_ai_provider, get_weather_provider
from app.db.models import Outfit
from app.main import app
from app.services import catalog_service
from app.services.providers.affiliate.mock import MockAffiliateProvider
from app.services.providers.ai.base import AIProvider
from app.services.providers.weather.base import (
    WeatherAttribution,
    WeatherProvider,
    WeatherSnapshot,
)
from tests.factories import make_catalog, make_wardrobe_item

CHAT = "/api/v1/stylist/chat"


@pytest.fixture(autouse=True)
def _synced_mock_catalog(db):
    """The catalog worker is off in tests; sync the mock catalog up front."""
    catalog_service.sync_catalog(db, affiliate=MockAffiliateProvider())


class _AI(AIProvider):
    """Deterministic chat/buy-check answers; records every call."""

    calls: list[dict] = []
    images: list[dict] = []

    def __init__(self, chat_json=None, image_json=None, chat_text=None):
        self._chat_text = chat_text
        self._chat = chat_json or {
            "reply": "Linen layers will beat the heat.",
            "looks": [
                {
                    "name": "Garden Party",
                    "note": "Pairs with your navy chinos.",
                    "pieces": [
                        {"category": "tops", "color": "white", "keywords": ["linen", "shirt"]},
                        {"category": "shoes", "color": "white", "keywords": ["sneakers"]},
                    ],
                },
                {
                    "name": "Evening",
                    "note": "",
                    "pieces": [
                        {"category": "top", "color": "black", "keywords": ["turtleneck"]},
                        {"category": "top", "color": "white", "keywords": ["linen"]},
                        {"category": "capes", "color": "red", "keywords": []},
                        {"category": "bottoms", "color": "gold", "keywords": ["saree"]},
                    ],
                },
                {
                    "name": "Nothing Fits",
                    "note": "",
                    "pieces": [{"category": "dresses", "keywords": ["lehenga"]}],
                },
            ],
        }
        self._image = image_json or {
            "verdict": "dont_buy",
            "score": 34,
            "fit_reason": "Boxy cut fights your usual silhouettes.",
            "value_reason": "High cost-per-wear for one occasion.",
            "gap_reason": "You already own three similar tops.",
        }

    async def chat(self, messages, *, model=None, system=None, max_tokens=1024, cache_system=False):
        _AI.calls.append({"messages": messages, "system": system})
        return self._chat_text if self._chat_text is not None else json.dumps(self._chat)

    async def analyze_image(self, image_bytes, prompt, *, media_type="image/jpeg", model=None, max_tokens=1024):
        _AI.images.append({"prompt": prompt, "media_type": media_type})
        return json.dumps(self._image)


def _use_ai(**kwargs):
    _AI.calls = []
    _AI.images = []
    app.dependency_overrides[get_ai_provider] = lambda: _AI(**kwargs)


class _Weather(WeatherProvider):
    async def current(self, lat, lon):
        return WeatherSnapshot(
            temp_c=14.2, feels_like_c=13.0, condition="Clear", humidity_pct=50, wind_kph=5.0
        )

    @property
    def attribution(self):
        return WeatherAttribution(
            service_name="Apple Weather",
            logo_light_url="https://example.test/light.png",
            logo_dark_url="https://example.test/dark.png",
            legal_url="https://example.test/legal",
        )


def _png() -> tuple[str, io.BytesIO, str]:
    from PIL import Image

    buf = io.BytesIO()
    Image.new("RGB", (8, 8), "white").save(buf, format="PNG")
    buf.seek(0)
    return ("item.png", buf, "image/png")


def _ask(client, question, **form):
    return client.post(CHAT, data={"question": question, **form})


def _wardrobe(db, user):
    """Newest first in the prompt: shoes #1, jeans #2, tee #3, coat #4."""
    coat = make_wardrobe_item(db, user, name="Camel Wool Coat", category="outerwear", color_name="camel")
    tee = make_wardrobe_item(db, user, name="White Tee", category="tops")
    jeans = make_wardrobe_item(db, user, name="Blue Jeans", category="bottoms", color_name="blue")
    boots = make_wardrobe_item(db, user, name="Brown Boots", category="shoes", color_name="brown")
    return coat, tee, jeans, boots


def _outfit_answer(items=(4, 3, 2, 1), **extra):
    return {
        "reply": "Friday looks cool and dry.",
        "outfits": [
            {
                "name": "Tailored Camel & Knit",
                "tag": "Dinner casual",
                "occasion": "date_night",
                "note": "Classic warmth.",
                "items": list(items),
            }
        ],
        "follow_ups": ["Make it dressier", "Swap the shoes", "x" * 60, "Make it dressier"],
        **extra,
    }


# --- chat: shop looks (what to buy) ----------------------------------------------


def test_chat_returns_looks_matched_to_real_products(authed_client):
    _use_ai()
    r = _ask(authed_client, "What do I wear to a summer wedding?")
    assert r.status_code == 200, r.text
    convo = r.json()
    assert convo["title"].startswith("What do I wear")
    assert len(convo["messages"]) == 2
    reply = convo["messages"][1]
    assert reply["content"] == "Linen layers will beat the heat."
    assert reply["outfits"] == []

    first, second = reply["looks"]
    assert first["name"] == "Garden Party"
    assert first["note"] == "Pairs with your navy chinos."
    # Colour + keyword hits pick the right product, not the cheapest.
    assert [i["name"] for i in first["items"]] == ["White Linen Shirt", "White Leather Sneakers"]
    shirt = first["items"][0]
    assert shirt["brand"] == "Everlane"
    assert shirt["price_cents"] == 6800
    assert shirt["product_url"] == "https://shop.example/001"
    assert first["total_price_cents"] == 6800 + 19500
    # The linen shirt isn't used twice, unknown categories and unmatched
    # pieces drop out, and a look with no matches is dropped.
    assert [i["name"] for i in second["items"]] == ["Black Turtleneck"]
    assert [look["name"] for look in reply["looks"]] == ["Garden Party", "Evening"]
    # The usage after this turn rides along.
    assert convo["usage"]["used"] == 1
    assert convo["usage"]["limit"] == 25


def test_chat_formal_piece_never_gets_a_casual_product(authed_client, db):
    make_catalog(db, genders=("women",))  # tagged: formality set
    user = authed_client.test_user
    user.shopping_style = "womens"
    db.commit()
    _use_ai(
        chat_json={
            "reply": "Go formal.",
            "looks": [
                {
                    "name": "Gala",
                    "pieces": [{"category": "tops", "formality": "formal", "keywords": ["top"]}],
                }
            ],
        }
    )
    reply = _ask(authed_client, "Gala?").json()["messages"][1]
    assert [i["name"] for i in reply["looks"][0]["items"]] == ["Women Black Top"]


def test_chat_unparseable_reply_is_shown_as_text(authed_client):
    _use_ai(chat_text="Wear what makes you happy!")
    reply = _ask(authed_client, "Help").json()["messages"][1]
    assert reply["content"] == "Wear what makes you happy!"
    assert reply["looks"] == []
    assert reply["outfits"] == []
    assert reply["follow_ups"] == []


# --- chat: outfits from the user's own wardrobe ---------------------------------


def test_chat_outfits_use_the_users_own_pieces(authed_client, db):
    coat, tee, jeans, boots = _wardrobe(db, authed_client.test_user)
    _use_ai(
        chat_json={
            **_outfit_answer(items=(4, 3, 2, 1, 4, 99)),
            "outfits": [
                {**_outfit_answer()["outfits"][0], "items": [4, 3, 2, 1, 4, 99]},
                {"name": "Too small", "items": [3]},  # one piece isn't an outfit
            ],
        }
    )
    reply = _ask(authed_client, "What should I wear to dinner on Friday?").json()["messages"][1]
    (outfit,) = reply["outfits"]
    assert outfit["name"] == "Tailored Camel & Knit"
    assert outfit["tag"] == "Dinner casual"
    # #4 is the oldest piece (the coat); repeats and unknown numbers drop.
    assert [i["name"] for i in outfit["items"]] == [
        "Camel Wool Coat",
        "White Tee",
        "Blue Jeans",
        "Brown Boots",
    ]
    assert outfit["items"][0]["item_id"] == str(coat.id)
    assert outfit["outfit_id"] is None and outfit["saved"] is False
    # Follow-ups: short, unique, at most 4.
    assert reply["follow_ups"] == ["Make it dressier", "Swap the shoes"]

    system = _AI.calls[-1]["system"]
    assert "#4 Camel Wool Coat [outerwear | camel" in system
    assert "#1 Brown Boots [shoes | brown" in system


def test_chat_system_knows_the_user_and_leaves_starter_pieces_out(authed_client, db):
    user = authed_client.test_user
    user.shopping_style = "mens"
    user.style_goals = ["look sharper at work"]
    user.style_profile = {"style_aesthetics": ["minimalist"], "occupation": "Nurse"}
    db.commit()
    make_wardrobe_item(db, user, name="Navy Blazer", category="outerwear", color_name="navy")
    make_wardrobe_item(db, user, name="Starter Tee", is_starter_wardrobe=True)
    _use_ai()
    _ask(authed_client, "Wedding?")

    system = _AI.calls[-1]["system"]
    assert "Shops for: menswear." in system
    assert "look sharper at work" in system
    assert "style aesthetics: minimalist." in system
    assert "Nurse" not in system  # occupation stays out of the prompt
    assert "#1 Navy Blazer [outerwear | navy" in system
    assert "Starter Tee" not in system  # starter pieces aren't theirs
    assert "- tops: " in system  # the shop's vocabulary


def test_chat_follow_up_sends_the_conversation_so_far(authed_client, db):
    _wardrobe(db, authed_client.test_user)
    _use_ai(chat_json={**_outfit_answer(), "looks": _AI()._chat["looks"][:1]})
    convo = _ask(authed_client, "Friday dinner?").json()
    r = _ask(authed_client, "Make it dressier", conversation_id=convo["id"])
    assert len(r.json()["messages"]) == 4

    sent = _AI.calls[-1]["messages"]
    assert [m["role"] for m in sent] == ["user", "assistant", "user"]
    assert sent[0]["content"] == "Friday dinner?"
    recap = sent[1]["content"]
    assert "[Outfits shown: Tailored Camel & Knit (Camel Wool Coat, White Tee" in recap
    assert "[Looks shown: Garden Party (~$263: White Linen Shirt $68" in recap
    assert sent[2]["content"].startswith("Make it dressier")

    history = authed_client.get(f"{CHAT}/history").json()
    assert len(history["conversations"]) == 1


def test_chat_with_weather_tells_the_ai_and_shows_attribution(authed_client):
    app.dependency_overrides[get_weather_provider] = _Weather
    _use_ai()
    convo = _ask(authed_client, "What should I wear?", lat="43.6", lon="-79.4").json()
    turn = _AI.calls[-1]["messages"][-1]["content"]
    assert turn.startswith("What should I wear?")
    assert "(Weather where I am now: 14°C, clear.)" in turn
    reply = convo["messages"][1]
    assert reply["weather"]["temp_c"] == 14.2
    assert convo["weather_attribution"]["service_name"] == "Apple Weather"
    # The question is stored as asked, without the weather note.
    assert convo["messages"][0]["content"] == "What should I wear?"


def test_chat_question_with_a_photo(authed_client):
    _use_ai()
    convo = authed_client.post(
        CHAT, data={"question": "Does this go with my jeans?"}, files={"photo": _png()}
    ).json()
    turn = _AI.calls[-1]["messages"][-1]
    image, text = turn["content"]
    assert image["type"] == "image"
    assert image["source"]["media_type"] == "image/png"
    assert text["type"] == "text"
    assert text["text"].startswith("Does this go with my jeans?")
    assert convo["messages"][0]["photo"] is True

    # A follow-up replays the photo turn as text only.
    _ask(authed_client, "And with a skirt?", conversation_id=convo["id"])
    replay = _AI.calls[-1]["messages"][0]["content"]
    assert replay == "[sent a photo of a piece] Does this go with my jeans?"


def test_chat_rejects_a_non_image_photo(authed_client):
    _use_ai()
    r = authed_client.post(
        CHAT,
        data={"question": "this?"},
        files={"photo": ("x.txt", io.BytesIO(b"hello"), "text/plain")},
    )
    assert r.status_code == 415


def test_chat_conversation_by_id_owner_only(authed_client, client, make_user, auth_headers):
    _use_ai()
    convo = _ask(authed_client, "Date night?").json()
    r = authed_client.get(f"{CHAT}/{convo['id']}")
    assert r.status_code == 200
    assert r.json()["messages"][1]["looks"]

    stranger = make_user(email="stranger@example.com")
    r = client.get(f"{CHAT}/{convo['id']}", headers=auth_headers(stranger))
    assert r.status_code == 404
    r = client.post(
        CHAT,
        data={"question": "hi", "conversation_id": convo["id"]},
        headers=auth_headers(stranger),
    )
    assert r.status_code == 404


def test_chat_old_suggestion_conversations_still_load(authed_client, db):
    from app.db.models import AdvisorConversation

    old = AdvisorConversation(
        user_id=authed_client.test_user.id,
        title="Old",
        messages=[
            {"role": "user", "content": "Old question"},
            {
                "role": "assistant",
                "content": "Old answer",
                "suggestions": [{"name": "Shirt", "category": "tops", "reason": "r"}],
            },
        ],
    )
    db.add(old)
    db.commit()
    r = authed_client.get(f"{CHAT}/{old.id}")
    assert r.status_code == 200
    assert r.json()["messages"][1]["looks"] is None
    assert r.json()["messages"][1]["outfits"] is None


def test_chat_weekly_limit_is_25_then_429_with_plans(authed_client):
    _use_ai()
    for _ in range(25):
        assert _ask(authed_client, "hi").status_code == 200
    r = _ask(authed_client, "one more")
    assert r.status_code == 429
    detail = r.json()["detail"]
    assert detail["resource"] == "advisor"
    assert detail["limit"] == 25
    assert detail["plans"]


# --- Wear This / Save / feedback --------------------------------------------------


def test_wear_this_makes_a_real_outfit_and_logs_it(authed_client, db):
    _wardrobe(db, authed_client.test_user)
    _use_ai(chat_json=_outfit_answer())
    convo = _ask(authed_client, "Friday?").json()
    url = f"{CHAT}/{convo['id']}/messages/1/outfits/0/wear"

    r = authed_client.post(url)
    assert r.status_code == 200, r.text
    outfit = db.get(Outfit, __import__("uuid").UUID(r.json()["outfit_id"]))
    assert outfit.generation_method == "stylist_chat"
    assert outfit.occasion == "date_night"
    assert outfit.is_logged
    assert outfit.slot is None  # not one of Today's looks
    assert [i["name"] for i in outfit.items][:2] == ["Camel Wool Coat", "White Tee"]

    again = authed_client.post(url).json()
    assert again["outfit_id"] == str(outfit.id)  # same outfit, not a new one
    snap = authed_client.get(f"{CHAT}/{convo['id']}").json()["messages"][1]["outfits"][0]
    assert snap["outfit_id"] == str(outfit.id)
    assert snap["worn"] is True

    # Today's "outfits generated" count doesn't include it.
    dash = authed_client.get("/api/v1/today/dashboard").json()
    assert dash["usage"]["outfits_generated_today"] == 0


def test_save_toggles_the_chat_outfit_in_favourites(authed_client, db):
    _wardrobe(db, authed_client.test_user)
    _use_ai(chat_json=_outfit_answer())
    convo = _ask(authed_client, "Friday?").json()
    url = f"{CHAT}/{convo['id']}/messages/1/outfits/0/save"
    first = authed_client.post(url).json()
    assert first["saved"] is True
    assert authed_client.post(url).json() == {"outfit_id": first["outfit_id"], "saved": False}
    snap = authed_client.get(f"{CHAT}/{convo['id']}").json()["messages"][1]["outfits"][0]
    assert snap["saved"] is False


def test_wear_this_when_a_piece_was_deleted(authed_client, db):
    coat, tee, jeans, boots = _wardrobe(db, authed_client.test_user)
    _use_ai(chat_json=_outfit_answer(items=(4, 3)))
    convo = _ask(authed_client, "Friday?").json()
    db.delete(tee)
    db.commit()
    r = authed_client.post(f"{CHAT}/{convo['id']}/messages/1/outfits/0/wear")
    assert r.status_code == 409
    assert r.json()["detail"]["error"] == "gone"


def test_wear_unknown_outfit_or_message_404(authed_client, db):
    _wardrobe(db, authed_client.test_user)
    _use_ai(chat_json=_outfit_answer())
    convo = _ask(authed_client, "Friday?").json()
    assert authed_client.post(f"{CHAT}/{convo['id']}/messages/1/outfits/5/wear").status_code == 404
    assert authed_client.post(f"{CHAT}/{convo['id']}/messages/0/outfits/0/wear").status_code == 404


def test_feedback_on_an_answer(authed_client):
    _use_ai()
    convo = _ask(authed_client, "hi").json()
    url = f"{CHAT}/{convo['id']}/messages/1/feedback"
    assert authed_client.put(url, json={"value": "up"}).json()["messages"][1]["feedback"] == "up"
    assert authed_client.put(url, json={"value": None}).json()["messages"][1]["feedback"] is None
    # Only answers take feedback.
    r = authed_client.put(f"{CHAT}/{convo['id']}/messages/0/feedback", json={"value": "up"})
    assert r.status_code == 404


# --- Buy or Skip ------------------------------------------------------------------------


def test_buy_check_photo_verdict_and_history(authed_client, db):
    make_wardrobe_item(db, authed_client.test_user, name="Linen Tee", category="tops")
    _use_ai()
    r = authed_client.post(
        "/api/v1/stylist/buy-check",
        files={"file": _png()},
        data={"product_name": "Boxy Linen Top"},
    )
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["verdict"] == "dont_buy"
    assert body["score"] == 34
    assert body["source"] == "photo"
    assert body["image_url"] is None  # uploaded photos aren't kept
    # Judged against what they own.
    prompt = _AI.images[-1]["prompt"]
    assert "(Boxy Linen Top)" in prompt
    assert "Their wardrobe (1 pieces):\n- tops | white | casual" in prompt

    history = authed_client.get("/api/v1/stylist/buy-check/history").json()
    assert [c["product_name"] for c in history["checks"]] == ["Boxy Linen Top"]
    assert history["usage"] == {"used": 1, "limit": 5, "remaining": 4, "percentage": 20.0}


def test_buy_check_weekly_limit_of_five(authed_client):
    _use_ai()
    for _ in range(5):
        assert authed_client.post("/api/v1/stylist/buy-check", files={"file": _png()}).status_code == 200
    r = authed_client.post("/api/v1/stylist/buy-check", files={"file": _png()})
    assert r.status_code == 429
    assert r.json()["detail"]["resource"] == "buy_dont_buy"


def test_buy_check_unparseable_ai_degrades_not_500(authed_client):
    _use_ai(image_json={"nope": True})
    r = authed_client.post("/api/v1/stylist/buy-check", files={"file": _png()})
    assert r.status_code == 200
    assert r.json()["verdict"] == "buy"  # neutral fallback
    assert r.json()["score"] == 50


def test_buy_check_link_reads_the_page(authed_client):
    _use_ai()
    r = authed_client.post(
        "/api/v1/stylist/buy-check/link",
        json={"url": "https://www.shop.example/products/camel-wool-blazer"},
    )
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["source"] == "link"
    assert body["product_name"] == "Camel Wool Blazer"
    assert body["image_url"] == "https://www.shop.example/image.png"
    assert body["price_cents"] == 12900
    assert body["retailer"] == "shop.example"
    assert body["source_url"] == "https://www.shop.example/products/camel-wool-blazer"
    assert _AI.images[-1]["media_type"] == "image/png"


@pytest.mark.parametrize("path,code", [("blocked", "blocked"), ("no-image", "no_image")])
def test_buy_check_link_unreadable_page_costs_nothing(authed_client, path, code):
    _use_ai()
    r = authed_client.post(
        "/api/v1/stylist/buy-check/link", json={"url": f"https://shop.example/p/{path}"}
    )
    assert r.status_code == 422
    assert r.json()["detail"]["error"] == code
    history = authed_client.get("/api/v1/stylist/buy-check/history").json()
    assert history["usage"]["used"] == 0
    assert history["checks"] == []


def test_buy_check_link_rejects_non_http(authed_client):
    r = authed_client.post("/api/v1/stylist/buy-check/link", json={"url": "ftp://shop.example/x"})
    assert r.status_code == 422


def test_buy_check_link_out_of_checks_429_before_reading(authed_client):
    _use_ai()
    for _ in range(5):
        authed_client.post("/api/v1/stylist/buy-check", files={"file": _png()})
    r = authed_client.post(
        "/api/v1/stylist/buy-check/link", json={"url": "https://shop.example/p/coat"}
    )
    assert r.status_code == 429


# --- Gap Analyzer --------------------------------------------------------------------


def test_gap_analyzer_needs_ten_pieces(authed_client, db):
    for i in range(4):
        make_wardrobe_item(db, authed_client.test_user, name=f"Top {i}", category="tops")
    make_wardrobe_item(db, authed_client.test_user, name="Starter", is_starter_wardrobe=True)
    body = authed_client.get("/api/v1/stylist/gap-analyzer").json()
    assert body["ready"] is False
    assert body["item_count"] == 4  # starter pieces don't count
    assert body["min_items"] == 10
    assert body["needed_hint"] == "tops, bottoms, footwear, outerwear"
    assert [s["label"] for s in body["samples"]] == ["Tops"] * 4


def _ten(db, user):
    """11 pieces: tops (5/5) and bottoms (4/4) covered, shoes 2/3, no outerwear."""
    for i in range(5):
        make_wardrobe_item(db, user, name=f"Tee {i}", category="tops", color_name="white")
    for i in range(4):
        make_wardrobe_item(db, user, name=f"Jeans {i}", category="bottoms", color_name="blue")
    for i in range(2):
        make_wardrobe_item(db, user, name=f"Sneaker {i}", category="shoes", color_name="black")


def test_gap_analyzer_free_tier_sees_the_top_gap(authed_client, db):
    _ten(db, authed_client.test_user)
    body = authed_client.get("/api/v1/stylist/gap-analyzer").json()
    assert body["ready"] is True
    assert body["item_count"] == 11
    (gap,) = body["gaps"]
    assert gap["category"] == "outerwear"  # none owned: the biggest gap
    assert gap["label"] == "Outerwear"
    assert gap["priority"] == "high"
    assert gap["title"] == "A neutral tailored outer layer"
    assert gap["reason"].startswith("Pairs with 9 of your tops and bottoms")
    assert gap["outfits_unlocked"] == 5 * 4
    assert body["hidden_gaps"] == 1  # shoes too (2 of 3)
    assert 0 < body["score"] < body["score_after"] <= 100


def test_gap_analyzer_pro_sees_every_gap_and_what_they_have_plenty_of(authed_client, db):
    authed_client.post("/api/v1/subscription/upgrade", json={"plan": "pro_monthly"})
    _ten(db, authed_client.test_user)
    body = authed_client.get("/api/v1/stylist/gap-analyzer").json()
    assert [g["category"] for g in body["gaps"]] == ["outerwear", "shoes"]
    assert body["gaps"][1]["priority"] == "medium"
    assert body["hidden_gaps"] == 0
    assert body["plenty"] == [{"label": "Tops", "count": 5}, {"label": "Bottoms", "count": 4}]


# --- Home -----------------------------------------------------------------------------


def test_home_knows_the_user(authed_client, db):
    user = authed_client.test_user
    user.display_name = "Kugan Test"
    user.style_profile = {"color_palettes": ["earth_tones"]}
    db.commit()
    make_wardrobe_item(db, user, name="Camel Wool Coat | camel", category="outerwear")
    make_wardrobe_item(db, user, name="Tee", category="tops")

    body = authed_client.get("/api/v1/stylist/home").json()
    assert body["first_name"] == "Kugan"
    assert body["wardrobe_count"] == 2
    assert body["palette"] == "Earth tones"
    assert body["has_measurements"] is False
    prompts = {p["kind"]: p["text"] for p in body["prompts"]}
    assert prompts["outfits"] == "Build me 3 outfits around my camel wool coat"
    assert set(prompts) == {"occasion", "outfits", "gaps", "buy"}
    assert body["tip"]["title"]
    assert body["chats"]["limit"] == 25
    assert body["buy_checks"]["limit"] == 5
    assert body["is_pro"] is False


# --- AI down: nothing used ------------------------------------------------------------


class _DownAI(_AI):
    async def chat(self, *a, **k):
        from app.services.providers.ai.base import AIProviderError

        raise AIProviderError("ai_call_failed", "down")

    async def analyze_image(self, *a, **k):
        from app.services.providers.ai.base import AIProviderError

        raise AIProviderError("ai_call_failed", "down")


def test_ai_failure_uses_no_allowance(authed_client):
    app.dependency_overrides[get_ai_provider] = lambda: _DownAI()
    r = _ask(authed_client, "hi")
    assert r.status_code == 502
    assert r.json()["detail"]["error"] == "ai_unavailable"
    r = authed_client.post("/api/v1/stylist/buy-check", files={"file": _png()})
    assert r.status_code == 502
    home = authed_client.get("/api/v1/stylist/home").json()
    assert home["chats"]["used"] == 0
    assert home["buy_checks"]["used"] == 0
    assert authed_client.get(f"{CHAT}/history").json()["conversations"] == []
