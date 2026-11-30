from __future__ import annotations

from abc import ABC, abstractmethod
from dataclasses import dataclass


class LinkPreviewError(Exception):
    """Couldn't turn a product link into something to check.

    Codes: `invalid_url` (not an http(s) link to a public host), `blocked`
    (the site refused us: login wall, bot check, 4xx), `unreadable` (network
    failure, timeout, not HTML, too big) and `no_image` (the page has no
    product photo we can use)."""

    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code


@dataclass(frozen=True)
class LinkPreview:
    """What a product page says about itself (Open Graph / JSON-LD)."""

    url: str
    title: str | None
    image_url: str
    image_bytes: bytes
    media_type: str
    price_cents: int | None = None
    currency: str | None = None
    site_name: str | None = None


class LinkPreviewProvider(ABC):
    @abstractmethod
    async def fetch(self, url: str) -> LinkPreview:
        """The page's product title, photo (downloaded) and price. Raises
        LinkPreviewError."""
