"""Shop routes — feed sync/ordering, wishlist with price drops. (Chat, Buy
or Skip and the Gap Analyzer: test_stylist.py.)"""
from __future__ import annotations

import pytest

from app.services import catalog_service
from app.services.providers.affiliate.mock import MockAffiliateProvider
from tests.factories import make_catalog, make_wardrobe_item


@pytest.fixture(autouse=True)
def _synced_mock_catalog(db):
    """The catalog worker is off in tests; sync the mock catalog up front."""
    catalog_service.sync_catalog(db, affiliate=MockAffiliateProvider())


def test_feed_syncs_catalog_and_flags_measurements(authed_client):
    r = authed_client.get("/api/v1/shop/feed")
    assert r.status_code == 200, r.text
    body = r.json()
    assert len(body["products"]) == 12  # mock catalog
    assert body["measurements_complete"] is False


def test_feed_orders_thin_categories_first(authed_client, db):
    for i in range(6):
        make_wardrobe_item(db, authed_client.test_user, name=f"Top {i}", category="tops")
    r = authed_client.get("/api/v1/shop/feed")
    products = r.json()["products"]
    # Categories the user owns plenty of sink to the end of the feed.
    assert products[-1]["category"] == "tops"
    assert products[0]["category"] != "tops"


def test_feed_hides_the_other_genders_products(authed_client, db):
    make_catalog(db)
    user = authed_client.test_user
    user.shopping_style = "mens"
    db.commit()
    names = [p["name"] for p in authed_client.get("/api/v1/shop/feed").json()["products"]]
    assert any(n.startswith("Men ") for n in names)
    assert not any(n.startswith("Women ") for n in names)
    assert len([n for n in names if not n.startswith("Men ")]) == 12  # mock: no gender


def test_feed_etag_revalidates_with_304(authed_client, db):
    r = authed_client.get("/api/v1/shop/feed")
    etag = r.headers["etag"]
    again = authed_client.get("/api/v1/shop/feed", headers={"If-None-Match": etag})
    assert again.status_code == 304
    assert again.content == b""
    make_catalog(db, genders=("unisex",))  # catalog changed -> new body
    changed = authed_client.get("/api/v1/shop/feed", headers={"If-None-Match": etag})
    assert changed.status_code == 200
    assert changed.headers["etag"] != etag


# --- 7b advisor --------------------------------------------------------------


# --- 7e wishlist -----------------------------------------------------------------


def test_wishlist_add_list_remove_with_price_drop(authed_client):
    products = authed_client.get("/api/v1/shop/feed").json()["products"]
    coat = next(p for p in products if p["name"] == "Camel Overcoat")

    r = authed_client.post("/api/v1/shop/wishlist", json={"product_id": coat["id"]})
    assert r.status_code == 201, r.text
    items = r.json()["items"]
    assert len(items) == 1
    entry = items[0]
    # mock_009 has a live price below catalog -> a drop.
    assert entry["added_price_cents"] == 29000
    assert entry["current_price_cents"] == 23200
    assert entry["price_drop_cents"] == 5800

    r = authed_client.delete(f"/api/v1/shop/wishlist/{coat['id']}")
    assert r.status_code == 204
    assert authed_client.get("/api/v1/shop/wishlist").json()["items"] == []
    r = authed_client.delete(f"/api/v1/shop/wishlist/{coat['id']}")
    assert r.status_code == 404


def test_wishlist_add_unknown_product_404(authed_client):
    r = authed_client.post(
        "/api/v1/shop/wishlist",
        json={"product_id": "00000000-0000-0000-0000-000000000000"},
    )
    assert r.status_code == 404
