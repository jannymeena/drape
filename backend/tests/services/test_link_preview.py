"""Link preview (Buy or Skip "Paste a product link"): reading a product page,
and refusing links that point inside our network."""
from __future__ import annotations

import pytest

from app.services.providers.link_preview.base import LinkPreviewError
from app.services.providers.link_preview.http import (
    HttpLinkPreviewProvider,
    _pinned,
    _resolve,
    parse_product_page,
)

_OG_PAGE = """
<html><head>
<title>Ignored when og:title exists</title>
<meta property="og:title" content="Double-Breasted Wool Blazer">
<meta property="og:image" content="/img/blazer.jpg">
<meta property="og:site_name" content="Totême">
<meta property="product:price:amount" content="620.00">
<meta property="product:price:currency" content="usd">
</head><body></body></html>
"""

_LD_PAGE = """
<html><head><title>Shop</title>
<script type="application/ld+json">
{"@context": "https://schema.org", "@graph": [
  {"@type": "BreadcrumbList"},
  {"@type": "Product", "name": "Merino Turtleneck",
   "image": ["https://cdn.example/t1.jpg", "https://cdn.example/t2.jpg"],
   "offers": {"@type": "Offer", "price": "129", "priceCurrency": "CAD"}}
]}
</script></head></html>
"""


def test_reads_open_graph_product_tags():
    title, image, price, currency, site = parse_product_page(_OG_PAGE)
    assert title == "Double-Breasted Wool Blazer"
    assert image == "/img/blazer.jpg"  # made absolute by the caller
    assert price == 62000
    assert currency == "USD"
    assert site == "Totême"


def test_reads_json_ld_product():
    title, image, price, currency, site = parse_product_page(_LD_PAGE)
    assert title == "Merino Turtleneck"
    assert image == "https://cdn.example/t1.jpg"
    assert price == 12900
    assert currency == "CAD"
    assert site is None


def test_page_without_product_data_falls_back_to_title():
    title, image, price, _, _ = parse_product_page("<title> Just a page </title>")
    assert title == "Just a page"
    assert image is None and price is None


def test_european_decimal_price():
    _, _, price, _, _ = parse_product_page(
        '<meta property="product:price:amount" content="89,95">'
    )
    assert price == 8995


@pytest.mark.parametrize(
    "url",
    [
        "http://127.0.0.1/admin",
        "http://localhost:80/",
        "http://169.254.169.254/latest/meta-data/",  # cloud metadata
        "http://10.0.0.5/",
        "http://[::1]/",
        "https://shop.example:8443/item",  # odd port
        "ftp://shop.example/item",
        "https://user:pass@shop.example/item",
        "not a url",
    ],
)
async def test_refuses_internal_and_odd_links(url):
    with pytest.raises(LinkPreviewError) as e:
        await _resolve(url)
    assert e.value.code in ("invalid_url", "unreadable")


async def test_provider_refuses_before_any_request():
    with pytest.raises(LinkPreviewError) as e:
        await HttpLinkPreviewProvider().fetch("http://127.0.0.1:80/x")
    assert e.value.code == "invalid_url"


def test_pinned_request_keeps_the_sites_name():
    from app.services.providers.link_preview.http import _Target

    url, headers, ext = _pinned(
        _Target(url="https://shop.example/p/1?x=2", host="shop.example", ip="93.184.216.34")
    )
    assert url == "https://93.184.216.34/p/1?x=2"
    assert headers["Host"] == "shop.example"
    assert ext == {"sni_hostname": "shop.example"}
    assert "Zoura" in headers["User-Agent"]  # generic, no user details
