"""Phase 5a — profile setup request/response shapes.

The Literal types here are the source of truth for accepted values; the DB
columns (`users.shopping_style`, `users.age_range`) are plain VARCHAR and the
style-blueprint answers live in a single `users.style_profile` JSONB blob, so
we can extend the value set without a migration. If you add a new age band or
style goal, update the Literal here and clients will get a 422 for stale
values until they upgrade.

Onboarding is the 7-step "Style Blueprint" (see `handoff/` blueprints
`style_blueprint_*_of_7_*`). Each step posts one request model below and the
service advances `users.onboarding_last_step`.
"""
from __future__ import annotations

from datetime import datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, model_validator

ShoppingStyle = Literal["womens", "mens", "both", "prefer_not_to_say"]
AgeRange = Literal["18-24", "25-34", "35-44", "45-54", "55+", "prefer_not_to_say"]
StyleGoal = Literal[
    "time_saving",
    "polished",
    "maximize_wardrobe",
    "discover_style",
    "confidence",
    "reduce_clutter",
]

# ── Style-blueprint value sets (steps 2-7) ────────────────────────────────
BodyShape = Literal[
    "rectangle", "triangle", "inverted_triangle", "trapezoid", "oval", "hourglass"
]
TopsFit = Literal["slim", "regular", "loose"]
BottomsFit = Literal["skinny", "relaxed", "baggy"]
# Step 3 shows a gendered card set: `rugged`/`smart_casual` are the men's
# tiles, `bohemian`/`romantic` the women's; the other four are shared.
StyleAesthetic = Literal[
    "minimalist",
    "rugged",
    "bohemian",
    "professional",
    "streetwear",
    "smart_casual",
    "romantic",
    "avant_garde",
]
# Step 3's optional "Want to get more specific?" tags — the same six for
# every shopping style.
MicroAesthetic = Literal[
    "quiet_luxury",
    "french_chic",
    "monochrome",
    "coastal_grandmother",
    "artisanal_folk",
    "90s_slouch",
]
Undertone = Literal["warm", "cool", "neutral"]
# Step 5's "Colours I avoid" picker.
AvoidColor = Literal[
    "bright_orange",
    "neon_yellow",
    "magenta",
    "hot_pink",
    "lime_green",
    "mustard",
    "red",
    "purple",
    "olive",
    "beige",
    "grey",
    "black",
]
ColorPalette = Literal[
    "neutrals", "earth_tones", "jewel_tones", "pastels", "black_white", "bold_bright"
]
DressCode = Literal[
    "casual", "smart_casual", "business_casual", "business_formal", "uniform_other"
]
# Step 6 — what the user does (pick up to two) and how dressed up a typical
# day is.
Occupation = Literal[
    "office_corporate",
    "business",
    "marketing",
    "media_communications",
    "tech_remote",
    "creative_design",
    "healthcare",
    "education",
    "trades_outdoor",
    "hospitality_retail",
    "student",
    "self_employed",
    "not_working",
    "other",
]
DayFormality = Literal["athleisure", "casual", "smart_casual", "business", "formal"]
ImpressionGoal = Literal["work", "dating", "both"]
ShoppingFeeling = Literal["confident", "necessity", "frustrated", "exploring"]
Accessories = Literal["none", "minimal", "statement"]
BrandTier = Literal["fast_fashion", "premium", "luxury", "mix"]
ThreeMonthFeeling = Literal[
    "confident_anywhere",
    "found_my_look",
    "excited_not_stressed",
    "proud_no_second_guessing",
]

# The seven blueprint screens, then the reveal, then the app.
OnboardingStep = Literal[
    "style_blueprint_1",
    "style_blueprint_2",
    "style_blueprint_3",
    "style_blueprint_4",
    "style_blueprint_5",
    "style_blueprint_6",
    "style_blueprint_7",
    "style_blueprint_8",
    "style_blueprint_reveal",
    "today_dashboard",
]

# Steps from the pre-redesign 15-screen flow. Still accepted by save-progress
# so the standalone measurement screens (now reached from the Shop tab rather
# than onboarding) don't 422, but they no longer chain — see
# `profile_service._LEGACY_STEPS`.
LegacyOnboardingStep = Literal[
    "shopping_style_selection",
    "age_range",
    "style_goals",
    "pre_measurement_intro",
    "measurements_step_1",
    "measurements_step_2",
    "measurements_step_3",
    "measurements_step_4",
    "measurements_step_5",
    "measurements_step_6",
    "measurements_step_7",
    "measurements_step_8",
    "avatar_reveal",
]


class StyleBlueprintIdentityRequest(BaseModel):
    """Step 1 — who we're shopping for, and life stage."""

    shopping_style: ShoppingStyle
    # Nullable so the client can transmit "skip this step" explicitly.
    age_range: AgeRange | None = None


class StyleBlueprintFitRequest(BaseModel):
    """Step 2 — self-reported body shape and how clothes should sit."""

    # Nullable: "Not sure" is an explicit answer. Measurements entered later
    # derive a shape of their own (services/fit_profile.py).
    body_shape: BodyShape | None
    fit_tops: TopsFit
    fit_bottoms: BottomsFit


class StyleBlueprintAestheticsRequest(BaseModel):
    """Step 3 — the style card grid (gendered art, shared value set), plus
    the optional micro-aesthetic tags. Sending none (or leaving the field
    out) clears any picked before."""

    style_aesthetics: list[StyleAesthetic] = Field(min_length=1, max_length=8)
    micro_aesthetics: list[MicroAesthetic] = Field(default_factory=list, max_length=6)


class StyleBlueprintColorRequest(BaseModel):
    """Step 4 — skin tone: a shade on a 1 (fairest) to 10 (deepest) scale and
    the undertone. Both null when the user skips the step ("Skip for now")."""

    skin_shade: int | None = Field(default=None, ge=1, le=10)
    undertone: Undertone | None = None


class StyleBlueprintPalettesRequest(BaseModel):
    """Step 5 — the palettes the user gravitates to (at least one), and the
    colours they'd rather avoid (optional; none clears earlier picks)."""

    color_palettes: list[ColorPalette] = Field(min_length=1, max_length=6)
    avoid_colors: list[AvoidColor] = Field(default_factory=list, max_length=12)


class StyleBlueprintWorkRequest(BaseModel):
    """Step 6 — work and lifestyle: one or two occupations (`other` with its
    own words in `occupation_other`), the dress code (none when not working),
    how dressed up a typical day is, and where the user wants to impress."""

    occupations: list[Occupation] = Field(min_length=1, max_length=2)
    occupation_other: str | None = Field(default=None, max_length=40)
    dress_code: DressCode | None = None
    day_formality: DayFormality
    impression_goal: ImpressionGoal

    @model_validator(mode="after")
    def _consistent(self) -> "StyleBlueprintWorkRequest":
        if "not_working" in self.occupations and len(self.occupations) > 1:
            raise ValueError("not_working can't be combined with an occupation")
        other = (self.occupation_other or "").strip()
        if "other" in self.occupations and not other:
            raise ValueError("occupation_other is required with other")
        # Only kept when it describes the user's "other".
        self.occupation_other = other if "other" in self.occupations else None
        if "not_working" in self.occupations:
            self.dress_code = None
        elif self.dress_code is None:
            raise ValueError("dress_code is required unless not_working")
        return self


class StyleBlueprintShoppingRequest(BaseModel):
    """Step 7 — how the user feels about shopping and getting dressed (one
    to three), their accessories, and the type of brands they buy."""

    shopping_feelings: list[ShoppingFeeling] = Field(min_length=1, max_length=3)
    accessories: Accessories
    brand_tier: BrandTier


class StyleBlueprintGoalsRequest(BaseModel):
    """Step 8 — how the user wants to feel in three months (pick any, at
    least one) plus the (pre-existing) style goals."""

    three_month_feelings: list[ThreeMonthFeeling] = Field(min_length=1, max_length=4)
    style_goals: list[StyleGoal] = Field(min_length=1, max_length=10)


class SaveProgressRequest(BaseModel):
    """Records where the user paused so the next session resumes there."""

    last_completed_step: OnboardingStep | LegacyOnboardingStep


# Profile → "Brands and budget": what the user usually spends per item.
BudgetBand = Literal["under_50", "50_150", "150_400", "400_plus"]


class Sizes(BaseModel):
    """Profile → "Sizes": the labels the user shops in (free text, e.g. "S",
    "28", "8.5") — none required."""

    tops: str | None = Field(default=None, max_length=12)
    bottoms: str | None = Field(default=None, max_length=12)
    dresses: str | None = Field(default=None, max_length=12)
    shoes: str | None = Field(default=None, max_length=12)


class StyleProfileResponse(BaseModel):
    """The step 2-7 answers, as stored in `users.style_profile`. Every field is
    optional because the blob fills in one step at a time."""

    body_shape: BodyShape | None = None
    fit_tops: TopsFit | None = None
    fit_bottoms: BottomsFit | None = None
    style_aesthetics: list[StyleAesthetic] | None = None
    micro_aesthetics: list[MicroAesthetic] | None = None
    skin_shade: int | None = None
    undertone: Undertone | None = None
    color_palettes: list[ColorPalette] | None = None
    avoid_colors: list[AvoidColor] | None = None
    occupations: list[Occupation] | None = None
    occupation_other: str | None = None
    dress_code: DressCode | None = None
    day_formality: DayFormality | None = None
    impression_goal: ImpressionGoal | None = None
    shopping_feelings: list[ShoppingFeeling] | None = None
    accessories: Accessories | None = None
    brand_tier: BrandTier | None = None
    three_month_feelings: list[ThreeMonthFeeling] | None = None
    # Profile-only (not asked in onboarding).
    sizes: Sizes | None = None
    budget_band: BudgetBand | None = None
    budget_filter: bool | None = None


# Answers that shape outfits and stylist advice — changing one restyles
# today's looks. Sizes and budget only touch shopping.
STYLING_FIELDS = frozenset(
    {
        "shopping_style", "age_range", "body_shape", "fit_tops", "fit_bottoms",
        "style_aesthetics", "micro_aesthetics", "skin_shade", "undertone",
        "color_palettes", "avoid_colors", "occupations", "occupation_other",
        "dress_code", "day_formality", "impression_goal", "accessories",
        "style_goals", "three_month_feelings", "personalize",
    }
)


class StyleProfileUpdate(BaseModel):
    """Profile edit sheets: any subset of the answers, one sheet at a time.
    Same vocabularies as the Style Blueprint steps; only the fields sent are
    written (`exclude_unset`), and null clears a skippable answer."""

    shopping_style: ShoppingStyle | None = None
    age_range: AgeRange | None = None
    body_shape: BodyShape | None = None
    fit_tops: TopsFit | None = None
    fit_bottoms: BottomsFit | None = None
    style_aesthetics: list[StyleAesthetic] | None = Field(default=None, min_length=1, max_length=8)
    micro_aesthetics: list[MicroAesthetic] | None = Field(default=None, max_length=6)
    skin_shade: int | None = Field(default=None, ge=1, le=10)
    undertone: Undertone | None = None
    color_palettes: list[ColorPalette] | None = Field(default=None, min_length=1, max_length=6)
    avoid_colors: list[AvoidColor] | None = Field(default=None, max_length=12)
    occupations: list[Occupation] | None = Field(default=None, min_length=1, max_length=2)
    occupation_other: str | None = Field(default=None, max_length=40)
    dress_code: DressCode | None = None
    day_formality: DayFormality | None = None
    impression_goal: ImpressionGoal | None = None
    shopping_feelings: list[ShoppingFeeling] | None = Field(default=None, min_length=1, max_length=3)
    accessories: Accessories | None = None
    brand_tier: BrandTier | None = None
    style_goals: list[StyleGoal] | None = Field(default=None, min_length=1, max_length=10)
    three_month_feelings: list[ThreeMonthFeeling] | None = Field(default=None, min_length=1, max_length=4)
    sizes: Sizes | None = None
    budget_band: BudgetBand | None = None
    budget_filter: bool | None = None
    personalize: bool | None = None

    @model_validator(mode="after")
    def _consistent_work(self) -> "StyleProfileUpdate":
        if self.occupations is None:
            return self
        if "not_working" in self.occupations and len(self.occupations) > 1:
            raise ValueError("not_working can't be combined with an occupation")
        if "other" in self.occupations and not (self.occupation_other or "").strip():
            raise ValueError("occupation_other is required with other")
        if "not_working" in self.occupations:
            self.dress_code = None
        return self


class StyleProfileView(BaseModel):
    """Everything the profile hub's About You / Your Style rows show, and
    when each answer last changed ("Last changed Oct 12")."""

    shopping_style: ShoppingStyle | None = None
    age_range: AgeRange | None = None
    style_goals: list[StyleGoal] | None = None
    personalize: bool = True
    style_profile: StyleProfileResponse = StyleProfileResponse()
    changed_at: dict[str, datetime] = Field(default_factory=dict)
    # True when the change restyled today's looks ("Refreshing your outfit
    # ideas…"); only set on PATCH.
    restyled: bool = False


class OnboardingStatusResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    onboarding_completed: bool
    onboarding_last_step: str | None
    next_step: OnboardingStep
    shopping_style: ShoppingStyle | None = None
    age_range: AgeRange | None = None
    style_goals: list[StyleGoal] | None = None
    # Steps 2-7 of the blueprint, so a resumed flow prefills.
    style_profile: StyleProfileResponse = StyleProfileResponse()
    # Measurement progress for the Today resume banner (CTO doc 2 Screen 5).
    # Measurements left the onboarding chain in the 7-step redesign — they're
    # now entered from the Shop/Profile tabs — but the banner still reports
    # 0-8 fields saved; next id is None once the 7 required are in (weight is
    # optional and never blocks completion).
    measurement_steps_completed: int = 0
    next_incomplete_step: str | None = None


class ProfileStepResponse(BaseModel):
    """Returned by each /profile/* mutation: confirms persisted state + next route."""

    success: bool = True
    next_step: OnboardingStep
