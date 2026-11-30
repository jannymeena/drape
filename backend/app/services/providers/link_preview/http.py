"""Fetches a product page the user pasted and reads its Open Graph / JSON-LD
product data, then downloads the product photo.

The URL comes from the user, so every hop is guarded against server-side
request forgery: only http(s) on ports 80/443, the host must resolve to
public addresses only, the connection is pinned to the address we checked
(no DNS-rebinding window), redirects are followed by hand and re-checked,
and responses are size- and time-capped.
"""
from __future__ import annotations

import asyncio
import ipaddress
import json
import re
import socket
from dataclasses import dataclass
from decimal import Decimal, InvalidOperation
from html.parser import HTMLParser
from urllib.parse import urljoin, urlparse, urlunparse

import httpx
import structlog

from app.services.providers.link_preview.base import (
    LinkPreview,
    LinkPreviewError,
    LinkPreviewProvider,
)

_log = structlog.get_logger("link_preview")

_TIMEOUT = httpx.Timeout(8.0, connect=4.0)
_MAX_HTML_BYTES = 2_000_000
_MAX_IMAGE_BYTES = 8_000_000
_MAX_REDIRECTS = 4
_IMAGE_TYPES = {"image/jpeg", "image/png", "image/webp", "image/gif"}
# Honest and generic: no user or app details in what we send to shops.
_HEADERS = {
    "User-Agent": "Mozilla/5.0 (compatible; ZouraLinkPreview/1.0)",
    "Accept-Language": "en-CA,en;q=0.8",
}


@dataclass(frozen=True)
class _Target:
    url: str
    host: str
    ip: str


async def _resolve(url: str) -> _Target:
    p = urlparse(url)
    if p.scheme not in ("http", "https") or not p.hostname:
        raise LinkPreviewError("invalid_url", "That doesn't look like a product link.")
    if p.username or p.password:
        raise LinkPreviewError("invalid_url", "That doesn't look like a product link.")
    port = p.port or (443 if p.scheme == "https" else 80)
    if port not in (80, 443):
        raise LinkPreviewError("invalid_url", "That doesn't look like a product link.")
    try:
        infos = await asyncio.get_running_loop().getaddrinfo(
            p.hostname, port, type=socket.SOCK_STREAM
        )
    except (socket.gaierror, UnicodeError) as exc:
        raise LinkPreviewError("unreadable", "We couldn't reach that shop.") from exc
    addresses = {info[4][0] for info in infos}
    if not addresses:
        raise LinkPreviewError("unreadable", "We couldn't reach that shop.")
    for a in addresses:
        ip = ipaddress.ip_address(a.split("%", 1)[0])
        if not ip.is_global or ip.is_multicast:
            # Internal, loopback, link-local, metadata endpoints, ...
            raise LinkPreviewError("invalid_url", "That doesn't look like a product link.")
    return _Target(url=url, host=p.hostname, ip=sorted(addresses)[0])


def _pinned(target: _Target) -> tuple[str, dict[str, str], dict]:
    """The request URL with the checked IP in place of the host, plus the
    Host header and TLS name so the site still sees (and proves) its name."""
    p = urlparse(target.url)
    ip = f"[{target.ip}]" if ":" in target.ip else target.ip
    netloc = ip if p.port is None else f"{ip}:{p.port}"
    url = urlunparse(p._replace(netloc=netloc))
    headers = {**_HEADERS, "Host": p.netloc.rsplit("@", 1)[-1]}
    return url, headers, {"sni_hostname": target.host}


async def _get(
    client: httpx.AsyncClient, url: str, *, max_bytes: int, accept: str
) -> tuple[str, str, bytes]:
    """GET with redirects followed by hand (each hop re-checked). Returns
    (final url, content type, body)."""
    for _ in range(_MAX_REDIRECTS + 1):
        target = await _resolve(url)
        req_url, headers, ext = _pinned(target)
        headers["Accept"] = accept
        try:
            async with client.stream("GET", req_url, headers=headers, extensions=ext) as r:
                if r.is_redirect:
                    location = r.headers.get("location")
                    if not location:
                        raise LinkPreviewError("unreadable", "That page went nowhere.")
                    url = urljoin(url, location)
                    continue
                if 400 <= r.status_code < 500:  # login wall, bot check, gone
                    raise LinkPreviewError("blocked", "The shop didn't let us read that page.")
                if r.status_code >= 500:
                    raise LinkPreviewError("unreadable", "The shop's site isn't answering.")
                body = bytearray()
                async for chunk in r.aiter_bytes():
                    body.extend(chunk)
                    if len(body) > max_bytes:
                        raise LinkPreviewError("unreadable", "That page is too big to read.")
                ctype = r.headers.get("content-type", "").split(";", 1)[0].strip().lower()
                return url, ctype, bytes(body)
        except httpx.HTTPError as exc:
            raise LinkPreviewError("unreadable", "We couldn't reach that shop.") from exc
    raise LinkPreviewError("unreadable", "That page redirects too many times.")


class _PageParser(HTMLParser):
    """Collects <meta> tags, <title> and JSON-LD blocks."""

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.meta: dict[str, str] = {}
        self.title = ""
        self.json_ld: list[str] = []
        self._in_title = False
        self._in_ld = False
        self._ld = ""

    def handle_starttag(self, tag, attrs):
        a = {k.lower(): (v or "") for k, v in attrs}
        if tag == "meta":
            key = (a.get("property") or a.get("name") or a.get("itemprop") or "").lower()
            if key and "content" in a and key not in self.meta:
                self.meta[key] = a["content"].strip()
        elif tag == "title":
            self._in_title = True
        elif tag == "script" and a.get("type", "").lower() == "application/ld+json":
            self._in_ld, self._ld = True, ""

    def handle_endtag(self, tag):
        if tag == "title":
            self._in_title = False
        elif tag == "script" and self._in_ld:
            self._in_ld = False
            self.json_ld.append(self._ld)

    def handle_data(self, data):
        if self._in_title:
            self.title += data
        elif self._in_ld:
            self._ld += data


def _ld_products(blocks: list[str]) -> list[dict]:
    out: list[dict] = []

    def walk(node):
        if isinstance(node, list):
            for n in node:
                walk(n)
        elif isinstance(node, dict):
            kind = node.get("@type")
            kinds = kind if isinstance(kind, list) else [kind]
            if "Product" in kinds or "ProductGroup" in kinds:
                out.append(node)
            for key in ("@graph", "mainEntity", "itemListElement"):
                if key in node:
                    walk(node[key])

    for raw in blocks:
        try:
            walk(json.loads(raw))
        except (json.JSONDecodeError, RecursionError):
            continue
    return out


def _first_image(value) -> str | None:
    if isinstance(value, str):
        return value or None
    if isinstance(value, list):
        for v in value:
            if found := _first_image(v):
                return found
    if isinstance(value, dict):
        return _first_image(value.get("url") or value.get("contentUrl"))
    return None


def _cents(amount) -> int | None:
    if amount is None:
        return None
    text = re.sub(r"[^\d.,]", "", str(amount))
    if "," in text and "." not in text:
        text = text.replace(",", ".")
    text = text.replace(",", "")
    try:
        value = Decimal(text)
    except InvalidOperation:
        return None
    return int(value * 100) if value > 0 else None


def parse_product_page(html: str) -> tuple[str | None, str | None, int | None, str | None, str | None]:
    """(title, image url, price cents, currency, site name) from a page."""
    parser = _PageParser()
    try:
        parser.feed(html)
    except Exception:  # malformed HTML still yields whatever was read
        pass
    m = parser.meta
    products = _ld_products(parser.json_ld)
    ld = products[0] if products else {}
    offers = ld.get("offers")
    offer = offers[0] if isinstance(offers, list) and offers else offers
    offer = offer if isinstance(offer, dict) else {}

    title = (
        m.get("og:title")
        or (ld.get("name") if isinstance(ld.get("name"), str) else None)
        or m.get("twitter:title")
        or parser.title.strip()
        or None
    )
    image = m.get("og:image") or m.get("og:image:url") or _first_image(ld.get("image")) or m.get("twitter:image")
    price = _cents(
        m.get("product:price:amount")
        or m.get("og:price:amount")
        or offer.get("price")
        or offer.get("lowPrice")
    )
    currency = (
        m.get("product:price:currency")
        or m.get("og:price:currency")
        or offer.get("priceCurrency")
        or None
    )
    return (
        title[:200] if title else None,
        image,
        price,
        currency.upper()[:3] if isinstance(currency, str) and currency else None,
        m.get("og:site_name") or None,
    )


class HttpLinkPreviewProvider(LinkPreviewProvider):
    async def fetch(self, url: str) -> LinkPreview:
        url = url.strip()
        async with httpx.AsyncClient(
            timeout=_TIMEOUT, follow_redirects=False, trust_env=False
        ) as client:
            page_url, ctype, body = await _get(
                client, url, max_bytes=_MAX_HTML_BYTES, accept="text/html,application/xhtml+xml"
            )
            if ctype in _IMAGE_TYPES:
                # A link straight to a photo: check the photo itself.
                return LinkPreview(
                    url=page_url, title=None, image_url=page_url, image_bytes=body, media_type=ctype
                )
            if ctype and "html" not in ctype:
                raise LinkPreviewError("unreadable", "That link isn't a product page.")
            title, image, price, currency, site = parse_product_page(
                body.decode("utf-8", errors="replace")
            )
            if not image:
                raise LinkPreviewError("no_image", "We couldn't find a product photo there.")
            image_url = urljoin(page_url, image)
            _, image_type, image_bytes = await _get(
                client, image_url, max_bytes=_MAX_IMAGE_BYTES, accept="image/*"
            )
            if image_type not in _IMAGE_TYPES or not image_bytes:
                raise LinkPreviewError("no_image", "We couldn't find a product photo there.")
        _log.info("link_preview.fetched", host=urlparse(page_url).hostname, has_price=price is not None)
        return LinkPreview(
            url=page_url,
            title=title,
            image_url=image_url,
            image_bytes=image_bytes,
            media_type=image_type,
            price_cents=price,
            currency=currency,
            site_name=site or (urlparse(page_url).hostname or "").removeprefix("www.") or None,
        )
