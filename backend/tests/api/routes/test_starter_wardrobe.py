"""Starter wardrobe tests — the whole tagged catalog for the user's genders
(product links, occasions), keeping in step with the catalog (`refresh`),
idempotency, manual deactivation, and auto-deactivation at the threshold
the client counts down to."""
from __future__ import annotations

import pytest
from sqlalchemy import select

from app.db.models import Product, UserStarterWardrobe, WardrobeItem
from app.services import starter_wardrobe_service
from tests.factories import make_catalog, make_wardrobe_item


@pytest.fixture(autouse=True)
def _catalog(db):
    make_catalog(db)


def _set_style(db, user, style):
    user.shopping_style = style
    db.add(user)
    db.commit()


def _starter_items(db, user) -> list[WardrobeItem]:
    return list(
        db.scalars(
            select(WardrobeItem).where(
                WardrobeItem.user_id == user.id, WardrobeItem.is_starter_wardrobe.is_(True)
            )
        ).all()
    )


def _meet_minimum(db, user):
    """The user's own pieces at REAL_WARDROBE_MINIMUMS: "Enable wardrobe
    mode" is offered from here."""
    for n in range(2):
        make_wardrobe_item(db, user, name=f"My top {n}", category="tops")
        make_wardrobe_item(db, user, name=f"My bottom {n}", category="bottoms")


def _tagged(db, gender):
    return [
        p
        for p in db.scalars(select(Product)).all()
        if p.gender == gender and p.is_active and p.tagged_at is not None
    ]


def test_womens_starter_is_every_womens_product(authed_client, db):
    user = authed_client.test_user
    _set_style(db, user, "womens")
    r = authed_client.post("/api/v1/starter-wardrobe/assign", json={})
    assert r.status_code == 200, r.text
    assert r.json()["template_id"] == "awin_capsule"

    items = _starter_items(db, user)
    womens = _tagged(db, "women")
    assert {i.product_id for i in items} == {p.id for p in womens}
    # Starter items carry the product's image, cleaned name, occasions and
    # buy link.
    products = {p.id: p for p in womens}
    item = items[0]
    assert item.primary_image_url == products[item.product_id].image_url
    assert item.occasions == products[item.product_id].occasions
    assert "|" not in item.name
    listed = authed_client.get("/api/v1/wardrobe?limit=100").json()["items"]
    assert all(i["product_url"].startswith("https://www.awin1.com/") for i in listed)


def test_mens_starter_is_every_mens_product(authed_client, db):
    user = authed_client.test_user
    _set_style(db, user, "mens")
    assert authed_client.post("/api/v1/starter-wardrobe/assign", json={}).status_code == 200
    items = _starter_items(db, user)
    assert {i.product_id for i in items} == {p.id for p in _tagged(db, "men")}
    assert {i.category for i in items} == {"tops", "bottoms", "outerwear", "accessories"}


def test_both_gets_both_catalogs(authed_client, db):
    _set_style(db, authed_client.test_user, "both")
    authed_client.post("/api/v1/starter-wardrobe/assign", json={})
    assert len(_starter_items(db, authed_client.test_user)) == len(_tagged(db, "women")) + len(
        _tagged(db, "men")
    )


def test_refresh_follows_the_catalog(authed_client, db):
    user = authed_client.test_user
    _set_style(db, user, "mens")
    authed_client.post("/api/v1/starter-wardrobe/assign", json={})
    mens = _tagged(db, "men")
    gone, retagged = mens[0], mens[1]
    gone.is_active = False  # the feed dropped it
    retagged.occasions = ["gym"]
    new = Product(
        external_id="awin_men_new", name="New Tee | White", brand="boohoo", category="tops",
        price_cents=1500, currency="USD", image_url="https://img.example/new.jpg",
        product_url="https://www.awin1.com/pclick.php?p=new", retailer="boohoo men",
        gender="men", role="top", warmth="mid", formality="casual", occasions=["casual"],
        color_name="white", tagged_at=gone.tagged_at,
    )
    untagged = Product(
        external_id="awin_men_untagged", name="Untagged Tee", brand="boohoo", category="tops",
        price_cents=1500, currency="USD", image_url="https://img.example/u.jpg",
        product_url="https://www.awin1.com/pclick.php?p=u", retailer="boohoo men", gender="men",
    )
    db.add_all([new, untagged])
    db.commit()

    assert starter_wardrobe_service.refresh_all(db) == 1
    by_product = {i.product_id: i for i in _starter_items(db, user)}
    assert gone.id not in by_product
    assert new.id in by_product and untagged.id not in by_product
    assert by_product[retagged.id].occasions == ["gym"]


def test_refresh_leaves_an_inactive_starter_alone(authed_client, db):
    user = authed_client.test_user
    authed_client.post("/api/v1/starter-wardrobe/assign", json={})
    before = len(_starter_items(db, user))
    _meet_minimum(db, user)
    r = authed_client.post("/api/v1/starter-wardrobe/deactivate", json={"reason": "manual"})
    assert r.status_code == 200
    db.query(Product).update({Product.is_active: False})
    db.commit()
    assert starter_wardrobe_service.refresh(db, user=user) == (0, 0)
    assert len(_starter_items(db, user)) == before


def test_assign_succeeds_before_products_are_tagged_and_fills_in_later(
    authed_client, db
):
    """A thin catalog (fresh sync, AI tagging down) mustn't block finishing
    onboarding: the starter wardrobe is assigned empty and the catalog
    worker's refresh adds pieces once they're tagged."""
    tagged_at = db.scalars(select(Product.tagged_at)).first()
    db.query(Product).update({Product.tagged_at: None})
    db.commit()
    user = authed_client.test_user

    r = authed_client.post("/api/v1/starter-wardrobe/assign", json={})
    assert r.status_code == 200, r.text
    assert _starter_items(db, user) == []
    assignment = db.scalar(
        select(UserStarterWardrobe).where(UserStarterWardrobe.user_id == user.id)
    )
    assert assignment is not None and assignment.is_active

    db.query(Product).update({Product.tagged_at: tagged_at})
    db.commit()
    assert starter_wardrobe_service.refresh_all(db) == 1
    assert len(_starter_items(db, user)) > 0


def test_assign_materializes_items_into_wardrobe(authed_client, db):
    r = authed_client.post("/api/v1/starter-wardrobe/assign", json={})
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["items_materialized"] >= 1
    assert body["swapped"] is True

    # Confirm rows actually landed in wardrobe_items with the starter flag.
    starter_count = (
        db.query(WardrobeItem)
        .filter(
            WardrobeItem.user_id == authed_client.test_user.id,
            WardrobeItem.is_starter_wardrobe.is_(True),
        )
        .count()
    )
    assert starter_count == body["items_materialized"]


def test_assign_idempotent_when_user_has_real_items(authed_client, db):
    """First assign materializes; once the user has any real item, a re-assign
    must be a no-op (else we'd silently delete items the user ranked or wore)."""
    authed_client.post("/api/v1/starter-wardrobe/assign", json={})
    # Add 1 real item.
    make_wardrobe_item(db, authed_client.test_user, name="Real", is_starter_wardrobe=False)
    # Re-assign should not swap.
    r = authed_client.post("/api/v1/starter-wardrobe/assign", json={})
    assert r.status_code == 200
    body = r.json()
    assert body["items_materialized"] == 0
    assert body["swapped"] is False


def test_deactivate_marks_assignment_inactive(authed_client, db):
    authed_client.post("/api/v1/starter-wardrobe/assign", json={})
    _meet_minimum(db, authed_client.test_user)
    r = authed_client.post(
        "/api/v1/starter-wardrobe/deactivate", json={"reason": "manual"}
    )
    assert r.status_code == 200
    assert r.json()["assignment"]["is_active"] is False


def test_deactivate_idempotent_on_already_inactive(authed_client, db):
    authed_client.post("/api/v1/starter-wardrobe/assign", json={})
    _meet_minimum(db, authed_client.test_user)
    r1 = authed_client.post("/api/v1/starter-wardrobe/deactivate", json={"reason": "manual"})
    r2 = authed_client.post("/api/v1/starter-wardrobe/deactivate", json={"reason": "manual"})
    # Both succeed; second is a no-op (returns the same row).
    assert r1.status_code == 200
    assert r2.status_code == 200
    assert r2.json()["assignment"]["is_active"] is False


def test_deactivate_needs_the_minimum(authed_client, db):
    """"Enable wardrobe mode" from the minimum on (2 tops + 2 bottoms):
    below it the starter stays on, with a message the app shows."""
    assert starter_wardrobe_service.REAL_WARDROBE_MINIMUMS == {
        "tops": 2,
        "bottoms": 2,
        "shoes": 0,
        "outerwear": 0,
    }
    user = authed_client.test_user
    authed_client.post("/api/v1/starter-wardrobe/assign", json={})
    for n in range(2):
        make_wardrobe_item(db, user, name=f"Top {n}", category="tops")
    make_wardrobe_item(db, user, name="Bottom 0", category="bottoms")
    r = authed_client.post("/api/v1/starter-wardrobe/deactivate", json={})
    assert r.status_code == 409
    assert r.json()["detail"]["error"] == "below_minimum"
    assert "2 tops and 2 bottoms (or 2 dresses)" in r.json()["detail"]["message"]

    make_wardrobe_item(db, user, name="Bottom 1", category="bottoms")
    r = authed_client.post("/api/v1/starter-wardrobe/deactivate", json={})
    assert r.status_code == 200 and r.json()["assignment"]["is_active"] is False


@pytest.mark.parametrize(("style", "ok"), [("womens", True), ("both", True), ("mens", False)])
def test_two_dresses_meet_the_minimum_for_womenswear(authed_client, db, style, ok):
    user = authed_client.test_user
    _set_style(db, user, style)
    authed_client.post("/api/v1/starter-wardrobe/assign", json={})
    for n in range(starter_wardrobe_service.DRESS_MINIMUM):
        make_wardrobe_item(db, user, name=f"Dress {n}", category="dresses")
    r = authed_client.post("/api/v1/starter-wardrobe/deactivate", json={})
    assert r.status_code == (200 if ok else 409)


def _wardrobe_mode_at_minimum(authed_client, db):
    user = authed_client.test_user
    authed_client.post("/api/v1/starter-wardrobe/assign", json={})
    _meet_minimum(db, user)
    assert authed_client.post("/api/v1/starter-wardrobe/deactivate", json={}).status_code == 200
    return {
        i.name: i.id
        for i in db.scalars(
            select(WardrobeItem).where(
                WardrobeItem.user_id == user.id, WardrobeItem.is_starter_wardrobe.is_(False)
            )
        )
    }


def test_wardrobe_mode_cant_delete_below_the_minimum(authed_client, db):
    ids = _wardrobe_mode_at_minimum(authed_client, db)
    r = authed_client.delete(f"/api/v1/wardrobe/items/{ids['My top 0']}")
    assert r.status_code == 409
    assert r.json()["detail"]["error"] == "below_minimum"
    assert "Add a few more pieces before removing this one" in r.json()["detail"]["message"]

    # Re-filing it as something else takes it out of the tops just the same.
    r = authed_client.patch(
        f"/api/v1/wardrobe/items/{ids['My top 0']}", json={"category": "outerwear"}
    )
    assert r.status_code == 409

    # With a third top, one can go.
    make_wardrobe_item(db, authed_client.test_user, name="My top 2", category="tops")
    assert authed_client.delete(f"/api/v1/wardrobe/items/{ids['My top 0']}").status_code == 204


def test_starter_mode_deletes_freely(authed_client, db):
    user = authed_client.test_user
    authed_client.post("/api/v1/starter-wardrobe/assign", json={})
    _meet_minimum(db, user)
    top = db.scalar(select(WardrobeItem).where(WardrobeItem.name == "My top 0"))
    assert authed_client.delete(f"/api/v1/wardrobe/items/{top.id}").status_code == 204


def test_a_wardrobe_already_below_the_minimum_isnt_held(authed_client, db):
    """Never assigned a starter (wardrobe mode) with one top: removing a
    wrong scan is still allowed."""
    item = make_wardrobe_item(db, authed_client.test_user, name="Odd scan", category="tops")
    assert authed_client.delete(f"/api/v1/wardrobe/items/{item.id}").status_code == 204


def test_deactivate_without_assignment_returns_404(authed_client):
    """User who never had a starter wardrobe → can't deactivate one."""
    r = authed_client.post(
        "/api/v1/starter-wardrobe/deactivate", json={"reason": "manual"}
    )
    assert r.status_code == 404


@pytest.mark.parametrize("style", ["womens", "mens"])
def test_auto_deactivates_once_every_row_is_met(authed_client, db, style):
    """recompute_transition (called by `wardrobe_service.create_item`) flips
    is_active=false only once the user's own pieces meet every one of *their*
    rows (`real_wardrobe_targets`: womenswear adds dresses) — not at a blind
    count: a pile of tops doesn't make an outfit. Going through the API
    exercises the full hook chain; `make_wardrobe_item` would bypass it."""
    assert starter_wardrobe_service.REAL_WARDROBE_TARGETS == {
        "tops": 5,
        "bottoms": 4,
        "shoes": 3,
        "outerwear": 2,
    }
    assert starter_wardrobe_service.WOMENSWEAR_TARGETS == {"dresses": 2}

    user = authed_client.test_user
    _set_style(db, user, style)
    targets = starter_wardrobe_service.real_wardrobe_targets(user)
    assert ("dresses" in targets) is (style == "womens")
    authed_client.post("/api/v1/starter-wardrobe/assign", json={})

    def assignment():
        row = db.scalar(
            select(UserStarterWardrobe).where(UserStarterWardrobe.user_id == user.id)
        )
        db.refresh(row)
        return row

    def add(category, n):
        for i in range(n):
            r = authed_client.post(
                "/api/v1/wardrobe/items", json={"name": f"{category} {i}", "category": category}
            )
            assert r.status_code == 201, r.text

    # Plenty of pieces, but all one kind: still starter mode.
    add("tops", 15)
    assert assignment().is_active is True

    # Every row but one at its suggestion: still starter mode.
    *rest, (last, n) = [(c, n) for c, n in targets.items() if c != "tops"]
    for category, count in rest:
        add(category, count)
    add(last, n - 1)
    assert assignment().is_active is True

    # The last one in: wardrobe mode.
    add(last, 1)
    assert assignment().is_active is False
    assert assignment().deactivation_reason == "user_has_enough_items"


def test_retired_starter_items_drop_out_of_the_wardrobe(authed_client, db):
    """Doc 3 §Banner States 3: once the starter wardrobe retires the user
    "sees 100% real wardrobe". The rows are kept, but the default listing
    stops returning them."""
    authed_client.post("/api/v1/starter-wardrobe/assign", json={})

    listed = authed_client.get("/api/v1/wardrobe?limit=100").json()
    assert any(i["is_starter_wardrobe"] for i in listed["items"]), (
        "precondition: starter items are visible while the kit is active"
    )

    _meet_minimum(db, authed_client.test_user)
    authed_client.post("/api/v1/starter-wardrobe/deactivate", json={})

    listed = authed_client.get("/api/v1/wardrobe?limit=100").json()
    assert listed["items"] == [] or not any(
        i["is_starter_wardrobe"] for i in listed["items"]
    )
    # The count has to agree with the page, or pagination reports phantoms.
    assert listed["total"] == len(listed["items"])


def test_retired_starter_items_are_still_reachable_when_asked_for(authed_client, db):
    """Hidden by default, not deleted — an explicit filter still returns them,
    so the transition screens and any audit path keep working."""
    authed_client.post("/api/v1/starter-wardrobe/assign", json={})
    _meet_minimum(db, authed_client.test_user)
    authed_client.post("/api/v1/starter-wardrobe/deactivate", json={})

    listed = authed_client.get(
        "/api/v1/wardrobe?limit=100&is_starter_wardrobe=true"
    ).json()
    assert listed["total"] > 0
    assert all(i["is_starter_wardrobe"] for i in listed["items"])


def test_starter_mode_lists_own_pieces_before_starter_pieces(authed_client, db):
    """Starter mode shows both: the user's own items first, then the starter
    ones — even when a starter piece is newer."""
    user = authed_client.test_user
    make_wardrobe_item(db, user, name="My shirt")
    authed_client.post("/api/v1/starter-wardrobe/assign", json={})

    items = authed_client.get("/api/v1/wardrobe?limit=200").json()["items"]
    flags = [i["is_starter_wardrobe"] for i in items]
    assert flags[0] is False and True in flags
    assert flags == sorted(flags), "every own piece comes before every starter one"


def test_wardrobe_mode_never_lists_starter_pieces(authed_client, db):
    """Without an active starter wardrobe (never assigned) the listing is the
    user's own pieces only — even if stray starter rows exist."""
    user = authed_client.test_user
    make_wardrobe_item(db, user, name="My shirt")
    make_wardrobe_item(db, user, name="Stray starter", is_starter_wardrobe=True)

    listed = authed_client.get("/api/v1/wardrobe?limit=200").json()
    assert [i["name"] for i in listed["items"]] == ["My shirt"]
    assert listed["total"] == 1
