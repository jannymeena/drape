import uuid
from datetime import date, datetime
from enum import Enum as PyEnum
from typing import Optional

from sqlalchemy import (
    UUID,
    Boolean,
    Date,
    DateTime,
    Enum,
    ForeignKey,
    Index,
    Integer,
    LargeBinary,
    Numeric,
    SmallInteger,
    String,
    Text,
    UniqueConstraint,
    exists,
    func,
)
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import Mapped, column_property, mapped_column, relationship

from app.db.base import Base, TimestampMixin
from app.schemas.user import Role


class AuthMethod(str, PyEnum):
    email = "email"
    apple = "apple"
    google = "google"


class User(Base, TimestampMixin):
    __tablename__ = "users"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    email: Mapped[str] = mapped_column(String(255), unique=True, nullable=False, index=True)
    role: Mapped[Role] = mapped_column(
        Enum(Role, name="user_role"), nullable=False, default=Role.customer
    )
    is_active: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    display_name: Mapped[str] = mapped_column(String(120), nullable=False)

    password_hash: Mapped[Optional[str]] = mapped_column(String(255), nullable=True)
    auth_method: Mapped[AuthMethod] = mapped_column(
        Enum(AuthMethod, name="auth_method"), nullable=False
    )
    apple_id: Mapped[Optional[str]] = mapped_column(
        String(255), unique=True, index=True, nullable=True
    )
    google_id: Mapped[Optional[str]] = mapped_column(
        String(255), unique=True, index=True, nullable=True
    )
    agreed_to_terms: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    agreed_to_privacy: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    terms_agreed_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )

    # Onboarding state (filled in by Phase 5 routes; defaults are correct for new signups).
    onboarding_completed: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False
    )
    onboarding_last_step: Mapped[Optional[str]] = mapped_column(String(50), nullable=True)

    # Phase 5a — profile setup. shopping_style and style_goals are required to finish
    # onboarding; age_range, location, timezone are optional. CHECK constraints are
    # enforced by Pydantic Literal types in app/schemas/profile.py rather than DB CHECKs,
    # so adding a value (e.g. a new age band) doesn't require a migration.
    shopping_style: Mapped[Optional[str]] = mapped_column(String(30), nullable=True)
    age_range: Mapped[Optional[str]] = mapped_column(String(20), nullable=True)
    style_goals: Mapped[Optional[list[str]]] = mapped_column(JSONB, nullable=True)
    # Steps 2-7 of the 7-step Style Blueprint onboarding (body shape, fit,
    # aesthetics, undertone, palettes, work context, shopping habits, brand
    # tier, 3-month aspiration). One JSONB blob rather than 13 columns: the
    # answer set is design-driven and still moving, and nothing queries an
    # individual answer — it's read whole to personalize styling. Validated on
    # the way in by the Literals in app/schemas/profile.py.
    style_profile: Mapped[Optional[dict]] = mapped_column(JSONB, nullable=True)
    timezone: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    location: Mapped[Optional[str]] = mapped_column(String(120), nullable=True)
    # Editable profile-tab fields (no onboarding step writes these; the Edit
    # Profile screen does). Free-text, validated by Pydantic on the way in.
    gender: Mapped[Optional[str]] = mapped_column(String(30), nullable=True)
    phone: Mapped[Optional[str]] = mapped_column(String(40), nullable=True)
    # Opt-in to sharing the avatar in the (future) DRAPE Community feed.
    community_share_avatar: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default="false"
    )
    # §5.5.1 — separate, explicit opt-in to using a *derived* fit summary
    # (never raw cm) in outfit prompts. Default off; timestamp records when
    # consent was granted (nulled on revoke). Mirrors community_share_avatar.
    use_measurements_for_fit: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default="false"
    )
    measurements_fit_consent_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    # Provider-side billing customer id (Stripe `cus_...`), persisted on first
    # billing touch so user -> provider lookups need no search API round-trip.
    # The provider-side key remains metadata[user_id].
    payment_customer_id: Mapped[Optional[str]] = mapped_column(
        String(255), nullable=True
    )
    subscription_tier: Mapped[str] = mapped_column(
        String(20), nullable=False, default="free", server_default="free"
    )
    # Privacy and Data → "Personalize with my style profile". Off ⇒ outfits
    # and the stylist get general suggestions (no style answers, wardrobe
    # profile or measurements in the prompt).
    personalize: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=True, server_default="true"
    )
    # Pro granted outside the stores (Invite & Earn: a month per 10 activated
    # friends). Entitlement = an active store/Stripe subscription OR a grant
    # still running.
    pro_granted_until: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    # Invite & Earn. `referral_code` is this user's own code (minted on first
    # read); `referred_by_id` who invited them; `referral_activated_at` when
    # they became an "activated" friend (5 own wardrobe items);
    # `referral_rewards_granted` how many months this user has been granted
    # for their own invites (one per 10 activations).
    referral_code: Mapped[Optional[str]] = mapped_column(
        String(16), nullable=True, unique=True, index=True
    )
    referred_by_id: Mapped[Optional[uuid.UUID]] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="SET NULL"), nullable=True, index=True
    )
    referral_activated_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    referral_rewards_granted: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default="0"
    )

    profile: Mapped[Optional["Profile"]] = relationship(
        back_populates="user", uselist=False, cascade="all, delete-orphan"
    )
    settings: Mapped[Optional["UserSettings"]] = relationship(
        back_populates="user", uselist=False, cascade="all, delete-orphan"
    )

    @property
    def avatar_url(self) -> Optional[str]:
        """The user's avatar lives on the 1:1 profile row; surface it here so
        `UserResponse` can expose it without the client knowing about profiles."""
        return self.profile.avatar_url if self.profile else None


class Profile(Base, TimestampMixin):
    __tablename__ = "profiles"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        unique=True,
        nullable=False,
    )
    avatar_url: Mapped[Optional[str]] = mapped_column(String(512), nullable=True)
    bio: Mapped[Optional[str]] = mapped_column(String(2000), nullable=True)
    # Body/skin analysis derived once from the avatar photo (§5.5): a small
    # {body_type, skin_tone, styling_notes} blob fed into outfit generation so
    # suggestions account for the wearer. Null until an avatar is analyzed.
    body_analysis: Mapped[Optional[dict]] = mapped_column(JSONB, nullable=True)

    user: Mapped["User"] = relationship(back_populates="profile")


class UserSettings(Base, TimestampMixin):
    """1:1 user preferences for the Settings tab (notifications, appearance,
    units) plus a flexible JSONB blob for style preferences. Get-or-created on
    first read so every user has sensible defaults without a signup-time write."""

    __tablename__ = "user_settings"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        unique=True,
        nullable=False,
    )

    # Notifications
    push_enabled: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True, server_default="true")
    daily_outfit_suggestions: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True, server_default="true")
    outfit_reminders: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True, server_default="true")
    shopping_suggestions: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True, server_default="true")
    wardrobe_insights: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True, server_default="true")
    quiet_hours_enabled: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False, server_default="false")
    email_weekly_summary: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True, server_default="true")
    email_product_deals: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False, server_default="false")
    email_pro_offers: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False, server_default="false")

    # Appearance + units
    theme: Mapped[str] = mapped_column(String(10), nullable=False, default="light", server_default="light")
    unit_system: Mapped[str] = mapped_column(String(10), nullable=False, default="metric", server_default="metric")
    # Preferences (profile hub): ISO currency for prices, UI language
    # (English only for now), when the daily outfit reminder fires (local
    # HH:MM), and weather-alert pushes. "Deal drops" is `shopping_suggestions`.
    currency: Mapped[str] = mapped_column(String(3), nullable=False, default="CAD", server_default="CAD")
    language: Mapped[str] = mapped_column(String(5), nullable=False, default="en", server_default="en")
    outfit_reminder_time: Mapped[str] = mapped_column(String(5), nullable=False, default="07:30", server_default="07:30")
    weather_alerts: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True, server_default="true")

    # Flexible style-preferences blob (archetypes, boldness, etc.).
    style_preferences: Mapped[Optional[dict]] = mapped_column(JSONB, nullable=True)

    user: Mapped["User"] = relationship(back_populates="settings")


class SupportTicket(Base, TimestampMixin):
    """A contact / feature-request / bug-report submission. We persist rather
    than email so there's an auditable record; an email/queue side-effect can be
    added later behind the same service call."""

    __tablename__ = "support_tickets"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False
    )
    kind: Mapped[str] = mapped_column(String(20), nullable=False, index=True)  # contact|feature_request|bug_report
    subject: Mapped[Optional[str]] = mapped_column(String(200), nullable=True)
    message: Mapped[str] = mapped_column(String(5000), nullable=False)
    extra: Mapped[Optional[dict]] = mapped_column(JSONB, nullable=True)
    status: Mapped[str] = mapped_column(String(20), nullable=False, default="open", server_default="open")


class Product(Base, TimestampMixin):
    """Affiliate product synced from the AffiliateProvider catalog (7a).
    `external_id` is the provider's stable key; re-syncs upsert on it.

    The catalog worker keeps the table in step with the feed (products that
    leave it are deactivated, never deleted — wardrobe items and wishlists
    point at them) and AI-tags each product once. Tag columns stay NULL until
    `tagged_at` is set; only tagged products are offered to outfit generation
    and the starter capsule. `tag_hash` fingerprints the text the tags were
    derived from, so a rename re-tags but a price change doesn't."""

    __tablename__ = "products"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    external_id: Mapped[str] = mapped_column(String(100), unique=True, nullable=False)
    name: Mapped[str] = mapped_column(String(200), nullable=False)
    brand: Mapped[str] = mapped_column(String(100), nullable=False)
    category: Mapped[str] = mapped_column(String(30), nullable=False, index=True)
    price_cents: Mapped[int] = mapped_column(Integer, nullable=False)
    currency: Mapped[str] = mapped_column(
        String(3), nullable=False, default="CAD", server_default="CAD"
    )
    image_url: Mapped[str] = mapped_column(String(500), nullable=False)
    product_url: Mapped[str] = mapped_column(String(500), nullable=False)
    retailer: Mapped[str] = mapped_column(String(100), nullable=False)
    advertiser_id: Mapped[Optional[str]] = mapped_column(String(20), nullable=True)
    is_active: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=True, server_default="true"
    )

    # Outfit tags. gender: women | men | unisex (advertiser map, else AI).
    # role: top | bottom | dress | outerwear | shoes | accessory. warmth:
    # light | mid | heavy. formality uses the wardrobe vocabulary.
    gender: Mapped[Optional[str]] = mapped_column(String(10), nullable=True, index=True)
    role: Mapped[Optional[str]] = mapped_column(String(20), nullable=True)
    warmth: Mapped[Optional[str]] = mapped_column(String(10), nullable=True)
    formality: Mapped[Optional[str]] = mapped_column(String(20), nullable=True)
    occasions: Mapped[Optional[list[str]]] = mapped_column(JSONB, nullable=True)
    # The weather it's for (catalog_service.WEATHERS: rain | sun | cold |
    # heat); [] = no particular weather. Picks Today's "Shop the look".
    weather: Mapped[Optional[list[str]]] = mapped_column(JSONB, nullable=True)
    color_name: Mapped[Optional[str]] = mapped_column(String(50), nullable=True)
    # The style's in-stock sizes (normalised: "M", "8"); [] / null = unknown.
    sizes: Mapped[Optional[list[str]]] = mapped_column(JSONB, nullable=True)
    # The price before a sale, from the feed (null = not on sale).
    original_price_cents: Mapped[Optional[int]] = mapped_column(Integer, nullable=True)
    tag_hash: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    tagged_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True, index=True
    )


class WishlistItem(Base, TimestampMixin):
    """Saved product (7e). `added_price_cents` freezes the price at save time
    so a later provider price below it reads as a drop."""

    __tablename__ = "wishlists"
    __table_args__ = (UniqueConstraint("user_id", "product_id"),)

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    product_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("products.id", ondelete="CASCADE"),
        nullable=False,
    )
    added_price_cents: Mapped[int] = mapped_column(Integer, nullable=False)


class AdvisorConversation(Base, TimestampMixin):
    """AI Style Advisor thread (7b). `messages` is an append-only JSONB list of
    {role, content, suggestions?} dicts — one row per conversation."""

    __tablename__ = "ai_style_advisor_conversations"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    title: Mapped[str] = mapped_column(String(200), nullable=False)
    messages: Mapped[list] = mapped_column(JSONB, nullable=False, default=list)


class BuyDontBuyResult(Base, TimestampMixin):
    """One Buy/Don't-Buy verdict (7c) — persisted for the "recent checks" UI
    and so re-checks don't re-bill AI (the image goes through the AI cache)."""

    __tablename__ = "buy_dont_buy_results"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    product_name: Mapped[Optional[str]] = mapped_column(String(200), nullable=True)
    verdict: Mapped[str] = mapped_column(String(10), nullable=False)  # buy|dont_buy
    score: Mapped[int] = mapped_column(Integer, nullable=False)  # 0-100
    reasons: Mapped[dict] = mapped_column(JSONB, nullable=False, default=dict)
    # photo | link. A link check keeps the page, its product photo URL (the
    # shop's own, shown in Recent checks) and price; an uploaded photo isn't
    # kept anywhere.
    source: Mapped[str] = mapped_column(
        String(10), nullable=False, default="photo", server_default="photo"
    )
    source_url: Mapped[Optional[str]] = mapped_column(String(1000), nullable=True)
    image_url: Mapped[Optional[str]] = mapped_column(String(1000), nullable=True)
    price_cents: Mapped[Optional[int]] = mapped_column(Integer, nullable=True)
    currency: Mapped[Optional[str]] = mapped_column(String(3), nullable=True)
    retailer: Mapped[Optional[str]] = mapped_column(String(120), nullable=True)


class Device(Base, TimestampMixin):
    """A push-notification target. One row per device token; re-registering
    the same token moves it to the current user (people share devices and
    re-login), and refreshes updated_at as a liveness signal."""

    __tablename__ = "devices"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    platform: Mapped[str] = mapped_column(String(10), nullable=False)  # ios|android
    token: Mapped[str] = mapped_column(String(255), unique=True, nullable=False)


class Notification(Base, TimestampMixin):
    """One entry in the user's in-app Notifications feed (newest first, kept
    30 days). Written by the events that deserve one — a referred friend
    activating, a logging-streak milestone, the weekly free limit — and read
    by the app; nothing here is pushed to the phone. `dedupe_key` stops the
    same event landing twice (e.g. one limit entry per resource per week)."""

    __tablename__ = "notifications"
    __table_args__ = (UniqueConstraint("user_id", "dedupe_key"),)

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    kind: Mapped[str] = mapped_column(String(30), nullable=False)  # referral|streak|limit_reached
    title: Mapped[str] = mapped_column(String(120), nullable=False)
    body: Mapped[str] = mapped_column(String(300), nullable=False)
    data: Mapped[Optional[dict]] = mapped_column(JSONB, nullable=True)
    dedupe_key: Mapped[Optional[str]] = mapped_column(String(120), nullable=True)
    read_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )


class Subscription(Base, TimestampMixin):
    """One row per user. `users.subscription_tier` stays the fast entitlement
    switch every gate reads; this row is the billing record behind it.
    Cancellation is soft: cancel_at_period_end keeps Pro until the paid period
    lapses (lazy expiry on read — no scheduler needed pre-launch)."""

    __tablename__ = "subscriptions"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        unique=True,
        nullable=False,
    )
    plan: Mapped[str] = mapped_column(String(20), nullable=False)  # pro_monthly|pro_yearly
    status: Mapped[str] = mapped_column(  # active|canceled
        String(20), nullable=False, default="active", server_default="active"
    )
    price_cents: Mapped[int] = mapped_column(Integer, nullable=False)
    currency: Mapped[str] = mapped_column(
        String(3), nullable=False, default="CAD", server_default="CAD"
    )
    current_period_start: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False
    )
    current_period_end: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False
    )
    cancel_at_period_end: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default="false"
    )
    canceled_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    cancellation_reason: Mapped[Optional[str]] = mapped_column(
        String(200), nullable=True
    )
    # none | offered | accepted — the 3-step cancellation retention state.
    retention_offer: Mapped[str] = mapped_column(
        String(20), nullable=False, default="none", server_default="none"
    )
    provider: Mapped[str] = mapped_column(String(20), nullable=False)  # mock|stripe
    provider_subscription_id: Mapped[Optional[str]] = mapped_column(
        String(255), nullable=True
    )


class BillingRecord(Base, TimestampMixin):
    """Append-only charge/credit history shown on the Billing History screen."""

    __tablename__ = "billing_history"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    description: Mapped[str] = mapped_column(String(200), nullable=False)
    amount_cents: Mapped[int] = mapped_column(Integer, nullable=False)
    currency: Mapped[str] = mapped_column(
        String(3), nullable=False, default="CAD", server_default="CAD"
    )
    status: Mapped[str] = mapped_column(  # paid|refunded|failed
        String(20), nullable=False, default="paid", server_default="paid"
    )
    invoice_number: Mapped[Optional[str]] = mapped_column(String(50), nullable=True)
    occurred_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False
    )


class PaymentMethod(Base, TimestampMixin):
    """Stored payment instrument (tokenized upstream; we keep display fields)."""

    __tablename__ = "payment_methods"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    kind: Mapped[str] = mapped_column(String(20), nullable=False)  # card|apple_pay
    brand: Mapped[str] = mapped_column(String(20), nullable=False)
    last4: Mapped[str] = mapped_column(String(4), nullable=False)
    exp_month: Mapped[int] = mapped_column(Integer, nullable=False)
    exp_year: Mapped[int] = mapped_column(Integer, nullable=False)
    is_default: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default="false"
    )
    provider_payment_method_id: Mapped[str] = mapped_column(
        String(255), nullable=False
    )


class FeatureRequestVote(Base, TimestampMixin):
    """Public up/down vote on a feature-request ticket. One row per
    (user, ticket); vote is +1 or -1, and clearing a vote deletes the row."""

    __tablename__ = "feature_request_votes"
    __table_args__ = (UniqueConstraint("user_id", "ticket_id"),)

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    ticket_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("support_tickets.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    vote: Mapped[int] = mapped_column(Integer, nullable=False)  # +1 | -1


class RefreshToken(Base):
    __tablename__ = "refresh_tokens"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        index=True,
        nullable=False,
    )
    token_hash: Mapped[str] = mapped_column(String(64), unique=True, index=True, nullable=False)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    revoked_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False
    )


class WardrobeItem(Base, TimestampMixin):
    """A single garment in a user's wardrobe.

    Categorical fields (category, formality, pattern, season, added_via) are
    plain VARCHARs — Pydantic Literals in app/schemas/wardrobe.py are the
    source of truth for accepted values. Adding a new category doesn't need
    a migration.

    `cost_per_wear` is denormalized (purchase_price / worn_count) so the
    list view can sort/filter on it without a per-row computation. The
    service updates it whenever worn_count or purchase_price changes.
    """

    __tablename__ = "wardrobe_items"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )

    # Basic info
    name: Mapped[str] = mapped_column(String(200), nullable=False)
    category: Mapped[str] = mapped_column(String(50), nullable=False, index=True)
    subcategory: Mapped[Optional[str]] = mapped_column(String(50), nullable=True)

    # Images — uploaded via POST /wardrobe/items/{id}/images (Phase 5e).
    images: Mapped[Optional[list[str]]] = mapped_column(JSONB, nullable=True)
    primary_image_url: Mapped[Optional[str]] = mapped_column(String(500), nullable=True)
    # The piece alone on a transparent square (cutout_service): for pictures
    # of several pieces at once. Box = (x, y, w, h) of the piece on it, 0–1.
    cutout_url: Mapped[Optional[str]] = mapped_column(String(500), nullable=True)
    cutout_box: Mapped[Optional[list[float]]] = mapped_column(JSONB, nullable=True)
    # The ghost-mannequin shot's progress: not_started | processing |
    # completed | failed (schemas.wardrobe.MannequinState). Kept in step with
    # the item's mannequin jobs by image_job_service.sync_mannequin_state.
    mannequin_state: Mapped[str] = mapped_column(
        String(20), nullable=False, default="not_started", server_default="not_started"
    )

    # Attributes
    color_hex: Mapped[Optional[str]] = mapped_column(String(7), nullable=True)
    color_name: Mapped[Optional[str]] = mapped_column(String(50), nullable=True)
    pattern: Mapped[Optional[str]] = mapped_column(String(50), nullable=True)
    material: Mapped[Optional[str]] = mapped_column(String(100), nullable=True)
    formality: Mapped[Optional[str]] = mapped_column(String(20), nullable=True)
    season: Mapped[Optional[list[str]]] = mapped_column(JSONB, nullable=True)
    # Every occasion (occasion_rules.yaml keys) the piece suits, from the AI
    # (item_occasion_service). Null = not classified yet — done before the
    # piece is next styled; an edit to what it is clears it. Outfit prompts
    # offer only the pieces that suit the occasion.
    occasions: Mapped[Optional[list[str]]] = mapped_column(JSONB, nullable=True)

    # Brand & purchase
    brand: Mapped[Optional[str]] = mapped_column(String(100), nullable=True)
    purchase_price: Mapped[Optional[float]] = mapped_column(Numeric(10, 2), nullable=True)
    purchase_date: Mapped[Optional[datetime]] = mapped_column(Date, nullable=True)
    description: Mapped[Optional[str]] = mapped_column(String(2000), nullable=True)

    # Usage tracking
    worn_count: Mapped[int] = mapped_column(Integer, nullable=False, default=0, index=True)
    last_worn: Mapped[Optional[datetime]] = mapped_column(Date, nullable=True)
    cost_per_wear: Mapped[Optional[float]] = mapped_column(
        Numeric(10, 2), nullable=True, index=True
    )

    # Favorites
    is_favorite: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, index=True
    )
    favorited_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )

    # Starter wardrobe — Phase 5d. Starter items are AWIN products the user
    # doesn't own yet; `product_id` links back for the price + buy link.
    is_starter_wardrobe: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, index=True
    )
    product_id: Mapped[Optional[uuid.UUID]] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("products.id", ondelete="SET NULL"),
        nullable=True,
    )
    product: Mapped[Optional["Product"]] = relationship()

    @property
    def product_url(self) -> Optional[str]:
        return self.product.product_url if self.product is not None else None

    # Provenance
    added_via: Mapped[str] = mapped_column(String(20), nullable=False, default="manual")
    ai_detection_confidence: Mapped[Optional[int]] = mapped_column(Integer, nullable=True)
    # The scanner's untouched answer ({category, color, pattern, formality,
    # confidence, model}) for scanned items. Comparing it with the item's
    # current fields gives the scan accuracy per field and per model.
    ai_detection: Mapped[Optional[dict]] = mapped_column(
        JSONB(none_as_null=True), nullable=True
    )


class WardrobeWearLog(Base):
    """One row per (user, item, day). Drives worn_count / last_worn aggregates
    on wardrobe_items, plus the wear-history analytics in Phase 6d."""

    __tablename__ = "wardrobe_wear_log"
    __table_args__ = (
        UniqueConstraint("user_id", "item_id", "worn_date", name="uq_wear_log_user_item_date"),
    )

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    item_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("wardrobe_items.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    worn_date: Mapped[datetime] = mapped_column(Date, nullable=False, index=True)
    logged_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False
    )


class UserMeasurements(Base, TimestampMixin):
    """Body measurements stored as a single AES-256-GCM ciphertext blob.

    The plaintext is a UTF-8 JSON object: {"height_cm": 175.0, "weight_kg": 70.0, ...}.
    All values are in metric (cm/kg) regardless of the unit_system the user entered;
    the client converts before submitting.

    Storing as one opaque blob (rather than per-column) means:
      - PIPEDA: no operator with DB read can infer measurements without the DEK/KMS key.
      - Schema can grow (new fields like neck_cm) without a migration.
      - AAD = user_id ensures a row's ciphertext can't be relocated to another user.
    """

    __tablename__ = "user_measurements"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        unique=True,
        nullable=False,
    )
    ciphertext: Mapped[bytes] = mapped_column(LargeBinary, nullable=False)
    unit_system: Mapped[str] = mapped_column(String(10), nullable=False)
    is_complete: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    completed_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    # Reserved for KMS DEK rotation (Phase 7). Null while running on LocalAesEncryptor.
    encryption_key_id: Mapped[Optional[str]] = mapped_column(String(255), nullable=True)
    # §5.5.1 — coarse derived fit profile (body_shape / height_band / build).
    # Deliberately plaintext: categorical only, no measurements — this is the
    # ONLY measurement-derived data allowed to reach an AI prompt, and only
    # when users.use_measurements_for_fit consents. Recomputed on submit;
    # deleted with the row on DELETE /account (cascade).
    fit_profile: Mapped[Optional[dict]] = mapped_column(JSONB, nullable=True)


class StoreSubscription(Base, TimestampMixin):
    """A Pro subscription bought through the App Store or Google Play, as last
    verified with the store. One row per store subscription (Apple
    `original_transaction_id` / Google purchase token); store notifications
    and restores update it in place."""

    __tablename__ = "store_subscriptions"
    __table_args__ = (UniqueConstraint("platform", "store_id", name="uq_store_subscription"),)

    id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    platform: Mapped[str] = mapped_column(String(10), nullable=False)  # apple | google
    store_id: Mapped[str] = mapped_column(String(512), nullable=False)
    product_id: Mapped[str] = mapped_column(String(100), nullable=False)
    status: Mapped[str] = mapped_column(String(20), nullable=False)  # active | grace | expired | revoked
    expires_at: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True), nullable=True)
    auto_renew: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True, server_default="true")
    in_trial: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False, server_default="false")
    environment: Mapped[str] = mapped_column(String(20), nullable=False, default="production")


class UserStarterWardrobe(Base):
    """Records that a user was assigned a starter wardrobe (a capsule of AWIN
    products), and whether it's still active. Auto-deactivates once the user
    has enough real items — the threshold lives in starter_wardrobe_service.
    """

    __tablename__ = "user_starter_wardrobes"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        unique=True,
        nullable=False,
    )
    is_active: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=True, server_default="true"
    )
    assigned_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False
    )
    deactivated_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    deactivation_reason: Mapped[Optional[str]] = mapped_column(String(50), nullable=True)


class BannerDismissal(Base):
    """Per-user, per-banner "not now" timestamp (CTO doc 2 banner rules:
    dismissed banners stay hidden for 7 days). One row per (user, banner);
    re-dismissing refreshes dismissed_at."""

    __tablename__ = "banner_dismissals"
    __table_args__ = (UniqueConstraint("user_id", "banner"),)

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    banner: Mapped[str] = mapped_column(String(50), nullable=False)
    dismissed_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False
    )


class WardrobeTransitionTracking(Base):
    """One row per user. Updated whenever a wardrobe item is added or removed,
    plus when a starter wardrobe is assigned. Drives the "X% built from your
    own pieces" UX in the wardrobe tab and the auto-deactivation trigger."""

    __tablename__ = "wardrobe_transition_tracking"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        unique=True,
        nullable=False,
    )
    real_items_count: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default="0"
    )
    starter_items_count: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default="0"
    )
    percentage_real: Mapped[float] = mapped_column(
        Numeric(5, 2), nullable=False, default=0, server_default="0"
    )
    # 1.00 = use 100% starter items in outfits; 0.00 = use 100% real.
    blending_ratio: Mapped[float] = mapped_column(
        Numeric(3, 2), nullable=False, default=1.0, server_default="1.00"
    )
    last_updated: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False
    )


class ImageJob(Base, TimestampMixin):
    """One image to make for a wardrobe item, off the upload's request path
    (image_job_service + workers/image_worker.py): a ghost-mannequin shot of
    a photo (`kind="mannequin"`), or the item's folded cut-out
    (`kind="cutout"`), from the photo at `source_url`.

    `status`: pending → running → done | failed. A failed try (Google busy,
    a backdrop that won't key) goes back to pending with a later
    `next_attempt_at`, until the attempts run out. Values are the
    service's Literals, not a DB CHECK."""

    __tablename__ = "image_jobs"
    __table_args__ = (Index("ix_image_jobs_due", "status", "next_attempt_at"),)

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    item_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("wardrobe_items.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    kind: Mapped[str] = mapped_column(String(20), nullable=False)
    source_url: Mapped[str] = mapped_column(String(500), nullable=False)
    status: Mapped[str] = mapped_column(
        String(20), nullable=False, default="pending", server_default="pending"
    )
    attempts: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default="0"
    )
    next_attempt_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )
    last_error: Mapped[Optional[str]] = mapped_column(String(300), nullable=True)


# Whether a mannequin shot or cut-out is still being made for the item (a job
# pending or running): the app re-reads such items until their images land.
# Loaded with the item (an EXISTS on the indexed item_id); set here because
# ImageJob is declared after WardrobeItem.
WardrobeItem.images_pending = column_property(
    exists()
    .where(
        ImageJob.item_id == WardrobeItem.id,
        ImageJob.status.in_(("pending", "running")),
    )
    .correlate_except(ImageJob)
)


class Outfit(Base, TimestampMixin):
    """A generated outfit suggestion. Items reference wardrobe_items by id but
    are denormalized into JSONB so that historical outfits remain readable even
    if the user later edits or deletes the underlying items.

    `image_url` is intentionally nullable — per `plan.md` decision #2 we don't
    render flat-lay composites server-side; the client lays out the 4-item grid
    from the per-item primary_image_url stored in `items`.
    """

    __tablename__ = "outfits"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    occasion: Mapped[str] = mapped_column(String(50), nullable=False)
    # Today's outfits are styled for the day's plan (Plan a day): the plan's
    # occasion + dress level it was built for, and which of the day's up-to-3
    # looks it is (0-2). Null on outfits made outside Today (force-generate);
    # a plan change hides the old plan's outfits from Today.
    day_occasion: Mapped[Optional[str]] = mapped_column(String(30), nullable=True)
    dress_level: Mapped[Optional[str]] = mapped_column(String(20), nullable=True)
    slot: Mapped[Optional[int]] = mapped_column(SmallInteger, nullable=True)
    items: Mapped[list[dict]] = mapped_column(JSONB, nullable=False)
    image_url: Mapped[Optional[str]] = mapped_column(String(500), nullable=True)
    ai_reasoning_short: Mapped[Optional[str]] = mapped_column(String(500), nullable=True)
    ai_reasoning_full: Mapped[Optional[str]] = mapped_column(String(4000), nullable=True)
    compatibility_score: Mapped[Optional[int]] = mapped_column(Integer, nullable=True)
    weather_context: Mapped[Optional[dict]] = mapped_column(JSONB, nullable=True)
    using_starter_wardrobe: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default="false"
    )
    generation_method: Mapped[str] = mapped_column(String(50), nullable=False)
    is_logged: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default="false", index=True
    )
    logged_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    worn_count: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default="0"
    )
    is_favorite: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default="false", index=True
    )
    favorited_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )


class OutfitHistory(Base):
    """One row per (user, outfit, logged_at). Drives history queries and feeds
    the streak tracker. Deduped on (user_id, outfit_id, logged_at) to make
    repeated taps on Log idempotent within the same instant."""

    __tablename__ = "outfit_history"
    __table_args__ = (
        UniqueConstraint(
            "user_id", "outfit_id", "logged_at", name="uq_outfit_history_user_outfit_at"
        ),
    )

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    outfit_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("outfits.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    logged_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, index=True
    )
    shared: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default="false"
    )


class UsageTracking(Base):
    """One row per (user, week_start_date). Counts outfit generations and
    mix-and-match sessions inside the user's local timezone week. Limits are
    columns (not constants) so a future Pro upgrade can rewrite them in-place
    without touching service code."""

    __tablename__ = "usage_tracking"
    __table_args__ = (
        UniqueConstraint("user_id", "week_start_date", name="uq_usage_user_week"),
    )

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    # Monday in user's timezone — see usage_service._week_window_local.
    week_start_date: Mapped[datetime] = mapped_column(Date, nullable=False)
    outfits_generated: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default="0"
    )
    mix_and_match_sessions: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default="0"
    )
    outfit_limit: Mapped[int] = mapped_column(
        Integer, nullable=False, default=21, server_default="21"
    )
    mix_limit: Mapped[int] = mapped_column(
        Integer, nullable=False, default=3, server_default="3"
    )
    buy_dont_buy_checks: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default="0"
    )
    buy_dont_buy_limit: Mapped[int] = mapped_column(
        Integer, nullable=False, default=5, server_default="5"
    )
    advisor_questions: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default="0"
    )
    advisor_limit: Mapped[int] = mapped_column(
        Integer, nullable=False, default=10, server_default="10"
    )
    last_reset: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    next_reset: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )


class StreakTracking(Base):
    """One row per user. Updated whenever an outfit is logged. The 6d analytics
    will read from this; 6c writes the row on every successful /outfits/{id}/log
    so the toast metadata can decide between milestone, streak, and default."""

    __tablename__ = "streak_tracking"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        unique=True,
        nullable=False,
    )
    current_streak: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default="0"
    )
    longest_streak: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default="0"
    )
    last_logged_date: Mapped[Optional[datetime]] = mapped_column(Date, nullable=True)
    streak_started_at: Mapped[Optional[datetime]] = mapped_column(Date, nullable=True)
    total_outfits_logged: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default="0"
    )


class PasswordResetToken(Base):
    __tablename__ = "password_reset_tokens"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        index=True,
        nullable=False,
    )
    token_hash: Mapped[str] = mapped_column(String(64), unique=True, index=True, nullable=False)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    used_at: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False
    )


class TrendBrief(Base):
    """A weekly, web-researched brief of what's in fashion now, per audience
    ("womens" / "mens"). Written by the trend worker (`trend_service`) and
    fed to the outfit + advisor prompts so the stylist knows current trends,
    not just its training data. Rows are kept as history; readers take the
    newest per audience. `sources` holds the URLs the brief was built from."""

    __tablename__ = "trend_briefs"
    __table_args__ = (Index("ix_trend_briefs_audience_created", "audience", "created_at"),)

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    audience: Mapped[str] = mapped_column(String(20), nullable=False)
    brief: Mapped[str] = mapped_column(Text, nullable=False)
    sources: Mapped[list] = mapped_column(JSONB, nullable=False, default=list)
    model: Mapped[str] = mapped_column(String(100), nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )


class AIResponseCache(Base):
    """Content-addressed cache of `analyze_image` responses (§5.1).

    Durable memoization, not a volatile cache: the same garment photo always
    yields the same detection, so we key on a hash of the inputs and serve
    repeats for free. An eviction would mean re-paying Claude, which is why this
    lives in Postgres rather than Redis. Only `analyze_image` is cached.

    `cache_key` = sha256(model + media_type + image_bytes + prompt). The token
    columns are nullable — the provider interface returns only text today, so
    they stay empty until/unless usage is surfaced (§5.4).
    """

    __tablename__ = "ai_response_cache"

    cache_key: Mapped[str] = mapped_column(String(64), primary_key=True)
    model: Mapped[str] = mapped_column(String(100), nullable=False)
    call_type: Mapped[str] = mapped_column(String(32), nullable=False)
    response_text: Mapped[str] = mapped_column(Text, nullable=False)
    input_tokens: Mapped[Optional[int]] = mapped_column(Integer, nullable=True)
    output_tokens: Mapped[Optional[int]] = mapped_column(Integer, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )


class DayPlan(Base, TimestampMixin):
    """What the user said about one specific day (Plan a day / Plan your
    week): an override of the weekday's repeat rule, or a one-off plan.

    `plan_date` is the user's local app day (`core.localtime.user_today`).
    `skipped` marks "nothing planned this day" — it hides a weekly rule for
    that one date; occasion/dress are null then. Occasion and dress values
    are checked by the Pydantic Literals in `app/schemas/day_plan.py`, not
    DB CHECKs (same policy as `users`)."""

    __tablename__ = "day_plans"
    __table_args__ = (UniqueConstraint("user_id", "plan_date"),)

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    plan_date: Mapped[date] = mapped_column(Date, nullable=False)
    occasion: Mapped[Optional[str]] = mapped_column(String(30), nullable=True)
    dress_level: Mapped[Optional[str]] = mapped_column(String(20), nullable=True)
    note: Mapped[Optional[str]] = mapped_column(String(100), nullable=True)
    skipped: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default="false"
    )


class DayStylingRun(Base):
    """One styling of a day's plan for Today: how many looks the stylist
    made (0-3) and, with none, what the wardrobe is missing. Today asks the
    AI once per plan; a 0 stays until the wardrobe changes
    (`wardrobe_sig`), so the empty state doesn't re-ask on every open."""

    __tablename__ = "day_styling_runs"
    __table_args__ = (Index("ix_day_styling_runs_user_day", "user_id", "plan_date"),)

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
    )
    plan_date: Mapped[date] = mapped_column(Date, nullable=False)
    day_occasion: Mapped[str] = mapped_column(String(30), nullable=False)
    dress_level: Mapped[Optional[str]] = mapped_column(String(20), nullable=True)
    # starter | wardrobe — which pieces it styled from.
    mode: Mapped[str] = mapped_column(String(20), nullable=False)
    looks: Mapped[int] = mapped_column(SmallInteger, nullable=False)
    missing: Mapped[Optional[list[str]]] = mapped_column(JSONB, nullable=True)
    wardrobe_sig: Mapped[str] = mapped_column(String(80), nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )


class WeeklyPlanRule(Base, TimestampMixin):
    """"Repeat every <weekday>": the plan a weekday gets when that date has no
    `day_plans` row of its own.

    Effective-dated so changing a repeat never rewrites the past: a permanent
    change ends the old rule (`ends_on`) and starts a new one (`starts_on`).
    At most one rule covers any (user, weekday, date) — enforced by
    `day_plan_service`, which serializes a user's plan writes."""

    __tablename__ = "weekly_plan_rules"
    __table_args__ = (UniqueConstraint("user_id", "weekday", "starts_on"),)

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    # Monday = 0 … Sunday = 6 (Python's date.weekday()).
    weekday: Mapped[int] = mapped_column(SmallInteger, nullable=False)
    occasion: Mapped[str] = mapped_column(String(30), nullable=False)
    dress_level: Mapped[str] = mapped_column(String(20), nullable=False)
    note: Mapped[Optional[str]] = mapped_column(String(100), nullable=True)
    starts_on: Mapped[date] = mapped_column(Date, nullable=False)
    # Last day the rule applies; null = no end.
    ends_on: Mapped[Optional[date]] = mapped_column(Date, nullable=True)
