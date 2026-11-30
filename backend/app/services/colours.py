"""Colour families — the shared vocabulary for matching colours: a product's
or garment's free-text colour name ("baby pink", "grey marl", "Washed
Black") reduced to a family ("pink", "grey", "black"), which neutrals go
with anything, and which families each Style Blueprint palette means."""
from __future__ import annotations

from typing import Optional

# Matched as substrings, in this order (so "navy" wins over "blue" isn't an
# issue: neither contains the other).
NEUTRALS = (
    "black", "white", "grey", "charcoal", "navy", "cream", "ivory", "beige",
    "stone", "taupe", "khaki", "camel", "brown", "chocolate", "mocha", "tan",
    "denim", "stonewash", "slate", "silver", "ecru", "oatmeal", "sand", "nude",
)
ACCENTS = (
    "pink", "red", "burgundy", "wine", "plum", "purple", "lilac", "blue",
    "green", "forest", "olive", "sage", "yellow", "mustard", "orange", "rust",
    "gold", "leopard", "camo", "emerald", "mint", "teal", "coral",
)

# Style Blueprint `ColorPalette` → the families it covers.
PALETTE_FAMILIES: dict[str, frozenset[str]] = {
    "neutrals": frozenset(
        {"black", "white", "grey", "charcoal", "cream", "ivory", "beige", "stone",
         "taupe", "ecru", "oatmeal", "sand", "nude", "slate", "silver"}
    ),
    "earth_tones": frozenset(
        {"brown", "chocolate", "mocha", "tan", "camel", "khaki", "olive", "rust",
         "sage", "forest", "mustard", "sand", "stone", "beige"}
    ),
    "jewel_tones": frozenset({"navy", "emerald", "green", "burgundy", "wine", "plum", "purple", "teal", "blue"}),
    "pastels": frozenset({"pink", "lilac", "mint", "cream", "blue", "yellow"}),
    "black_white": frozenset({"black", "white", "grey", "charcoal", "ivory"}),
    "bold_bright": frozenset({"red", "orange", "yellow", "pink", "blue", "green", "coral", "purple"}),
}

# Style Blueprint `AvoidColor` → families.
AVOID_FAMILIES: dict[str, frozenset[str]] = {
    "bright_orange": frozenset({"orange"}),
    "neon_yellow": frozenset({"yellow"}),
    "magenta": frozenset({"pink", "purple"}),
    "hot_pink": frozenset({"pink"}),
    "lime_green": frozenset({"green"}),
    "mustard": frozenset({"mustard"}),
    "red": frozenset({"red"}),
    "purple": frozenset({"purple", "plum"}),
    "olive": frozenset({"olive"}),
    "beige": frozenset({"beige"}),
    "grey": frozenset({"grey", "charcoal"}),
    "black": frozenset({"black"}),
}


def colour_family(colour: Optional[str]) -> Optional[str]:
    """The family of a colour name; the name itself when it's none we know."""
    name = (colour or "").lower().replace("gray", "grey")
    if not name:
        return None
    for family in NEUTRALS + ACCENTS:
        if family in name:
            return family
    return name


def is_neutral(family: Optional[str]) -> bool:
    return family in NEUTRALS
