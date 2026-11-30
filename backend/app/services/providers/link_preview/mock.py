from __future__ import annotations

import base64
from urllib.parse import urlparse

from app.services.providers.link_preview.base import (
    LinkPreview,
    LinkPreviewError,
    LinkPreviewProvider,
)

# A 1x1 PNG — enough for the AI mock to "look at".
_PIXEL = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
)


class MockLinkPreviewProvider(LinkPreviewProvider):
    """Offline stand-in: any https link "works" and is titled from its last
    path segment; `/blocked` and `/no-image` paths fail like real sites."""

    async def fetch(self, url: str) -> LinkPreview:
        parsed = urlparse(url)
        if parsed.scheme not in ("http", "https") or not parsed.hostname:
            raise LinkPreviewError("invalid_url", "That doesn't look like a product link.")
        if parsed.path.rstrip("/").endswith("/blocked"):
            raise LinkPreviewError("blocked", "The shop didn't let us read that page.")
        if parsed.path.rstrip("/").endswith("/no-image"):
            raise LinkPreviewError("no_image", "We couldn't find a product photo there.")
        slug = parsed.path.rstrip("/").rsplit("/", 1)[-1] or parsed.hostname
        return LinkPreview(
            url=url,
            title=slug.replace("-", " ").replace("_", " ").strip().title() or None,
            image_url=f"https://{parsed.hostname}/image.png",
            image_bytes=_PIXEL,
            media_type="image/png",
            price_cents=12900,
            currency="CAD",
            site_name=parsed.hostname.removeprefix("www."),
        )
