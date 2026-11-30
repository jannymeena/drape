"""GET /shop/browse and /shop/browse/count — the Shop tab's catalog with
filters, sorting, search, the match score and the sections around it."""
from __future__ import annotations

from app.db.models import Product, WishlistItem
from tests.factories import make_catalog, make_wardrobe_item

URL = "/api/v1/shop/browse"


def _catalog(db):
    rows = make_catalog(db, genders=("women",))
    for p in rows:
        p.sizes = ["S", "M", "L"] if p.category in ("tops", "outerwear") else ["26", "28", "30"]
    db.commit()
    return rows


def _names(body):
    return [p["name"] for p in body["results"]]


def test_first_page_has_the_sections(authed_client, db):
    _catalog(db)
    body = authed_client.get(URL).json()
    assert body["total"] == len(body["results"]) > 0
    assert body["filters_active"] == 0
    assert body["gap"]["category"] == "tops"  # an empty wardrobe: tops first
    assert body["gap"]["phrase"]
    assert 0 < len(body["for_you"]) <= 10
    assert body["deals"] == [] and body["popular"] == []
    assert "black" in body["colour_facets"]
    second = authed_client.get(URL, params={"offset": 5}).json()
    assert second["for_you"] == [] and second["gap"] is None


def test_filters_narrow_and_count_agrees(authed_client, db):
    _catalog(db)
    params = {"category": ["tops", "outerwear"], "colour": "black", "price_max": 25}
    body = authed_client.get(URL, params=params).json()
    assert body["filters_active"] == 3
    assert body["results"] and all(
        p["category"] in ("tops", "outerwear") and "black" in p["name"].lower() and p["price_cents"] <= 2500
        for p in body["results"]
    )
    count = authed_client.get(URL + "/count", params=params).json()["count"]
    assert count == body["total"]


def test_occasion_search_and_sizes(authed_client, db):
    _catalog(db)
    evening = authed_client.get(URL, params={"occasion": "evening"}).json()["results"]
    tags = {str(p.id): set(p.occasions or []) for p in db.query(Product).all()}
    assert evening and all(
        {"date_night", "night_out", "wedding_guest"} & tags[p["id"]] for p in evening
    )
    assert len(evening) < authed_client.get(URL).json()["total"]
    found = authed_client.get(URL, params={"q": "navy top"}).json()
    assert _names(found) == ["Women Navy Top | navy | Size 10"]
    assert authed_client.get(URL, params={"size": "xl", "category": "tops"}).json()["total"] == 0
    assert authed_client.get(URL, params={"size": "m", "category": "tops"}).json()["total"] > 0


def test_use_my_sizes(authed_client, db):
    _catalog(db)
    authed_client.patch("/api/v1/profile/style-profile", json={"sizes": {"bottoms": "32"}})
    body = authed_client.get(URL, params={"my_sizes": True}).json()
    assert body["my_sizes"] == {"bottoms": "32"}
    assert all(p["category"] != "bottoms" for p in body["results"])  # none come in 32


def test_sort_by_price(authed_client, db):
    _catalog(db)
    up = [p["price_cents"] for p in authed_client.get(URL, params={"sort": "price_asc"}).json()["results"]]
    down = [p["price_cents"] for p in authed_client.get(URL, params={"sort": "price_desc"}).json()["results"]]
    assert up == sorted(up) and down == sorted(down, reverse=True)


def test_match_follows_the_palette_and_says_why(authed_client, db):
    _catalog(db)
    make_wardrobe_item(db, authed_client.test_user, name="Jeans", category="bottoms", color_name="blue")
    authed_client.patch(
        "/api/v1/profile/style-profile",
        json={"color_palettes": ["black_white"], "dress_code": "smart_casual", "occupations": ["marketing"]},
    )
    cards = {p["name"]: p for p in authed_client.get(URL, params={"limit": 60}).json()["results"]}
    black_top = cards["Women Black Top | black | Size 10"]
    red_dress = cards["Women Red Dress | red | Size 10"]
    assert black_top["match"] > red_dress["match"]
    assert black_top["reason"] == "Fills a gap"  # no tops of their own yet


def test_personalize_off_drops_the_match(authed_client, db):
    _catalog(db)
    authed_client.patch("/api/v1/profile/style-profile", json={"personalize": False})
    card = authed_client.get(URL).json()["results"][0]
    assert card["match"] is None and card["reason"] is None


def test_sale_available_says_whether_anything_is_on_sale(authed_client, db):
    rows = _catalog(db)
    assert authed_client.get(URL).json()["sale_available"] is False
    rows[0].original_price_cents = rows[0].price_cents + 500
    db.commit()
    assert authed_client.get(URL).json()["sale_available"] is True


def test_deals_need_a_sale_price_and_a_need(authed_client, db):
    rows = _catalog(db)
    top = next(p for p in rows if p.category == "tops")
    top.original_price_cents = top.price_cents + 1000
    db.commit()
    body = authed_client.get(URL).json()
    assert [d["id"] for d in body["deals"]] == [str(top.id)]  # tops are a gap
    assert body["deals"][0]["original_price_cents"] == top.price_cents + 1000
    on_sale = authed_client.get(URL, params={"on_sale": True}).json()
    assert [p["id"] for p in on_sale["results"]] == [str(top.id)]


def test_no_matches_offers_popular_in_your_palette(authed_client, db):
    _catalog(db)
    body = authed_client.get(URL, params={"colour": "emerald"}).json()
    assert body["total"] == 0 and body["results"] == []
    assert body["popular"]


def test_wishlisted_cards(authed_client, db):
    rows = _catalog(db)
    db.add(WishlistItem(user_id=authed_client.test_user.id, product_id=rows[0].id, added_price_cents=rows[0].price_cents))
    db.commit()
    cards = {p["id"]: p for p in authed_client.get(URL, params={"limit": 60}).json()["results"]}
    assert cards[str(rows[0].id)]["wishlisted"] is True
    assert cards[str(rows[1].id)]["wishlisted"] is False
