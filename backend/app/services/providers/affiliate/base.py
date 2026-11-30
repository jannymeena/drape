"""AffiliateProvider interface (7a) — product catalog + live prices.

Mock in dev without AWIN keys (seeded catalog); real AWIN feeds otherwise (11e).
"""
from __future__ import annotations

from abc import ABC, abstractmethod
from dataclasses import dataclass


class AffiliateProviderError(Exception):
    """The upstream catalog couldn't be loaded (and nothing cached to serve)."""

    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code


@dataclass(frozen=True)
class AffiliateProduct:
    external_id: str
    name: str
    brand: str
    category: str  # tops|bottoms|shoes|outerwear|dresses|accessories
    price_cents: int
    currency: str
    image_url: str
    product_url: str
    retailer: str
    advertiser_id: str | None = None  # AWIN advertiser (maps to a gender)
    # The style's in-stock sizes (normalised: "M", "8", "32"), every variant.
    sizes: tuple[str, ...] = ()
    # The price before a sale, when the feed says so (RRP above the price).
    original_price_cents: int | None = None


class AffiliateProvider(ABC):
    @abstractmethod
    def catalog(self) -> list[AffiliateProduct]:
        """Full product set to sync into the local `products` table."""

    @abstractmethod
    def current_price_cents(self, external_id: str) -> int | None:
        """Live price for one product (None = unknown/delisted)."""


_SIZE_WORDS = {
    "extra small": "XS", "x small": "XS", "x-small": "XS", "xsmall": "XS",
    "small": "S", "medium": "M", "large": "L",
    "extra large": "XL", "x large": "XL", "x-large": "XL", "xlarge": "XL",
    "xx large": "XXL", "xx-large": "XXL", "2xl": "XXL", "xxxl": "3XL",
}


def normalize_size(raw: str) -> str | None:
    """A feed's size label as the shop shows and filters it: words to
    letters ("Medium" → "M"), "UK 8" → "8", letters upper-cased. None when
    there's no size ("One Size" stays as "One Size")."""
    s = " ".join((raw or "").replace("UK", " ").replace("uk", " ").split()).strip()
    if not s:
        return None
    low = s.lower()
    if low in _SIZE_WORDS:
        return _SIZE_WORDS[low]
    if low in ("one size", "onesize", "os"):
        return "One Size"
    return s.upper() if len(s) <= 4 else s
