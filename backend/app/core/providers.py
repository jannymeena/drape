import structlog

from app.core.config import Settings, settings
from app.services.providers.ai.anthropic import AnthropicProvider
from app.services.providers.ai.base import AIProvider
from app.services.providers.ai.caching import CachingAIProvider
from app.services.providers.ai.mock import MockAIProvider
from app.services.providers.background_removal.base import BackgroundRemover
from app.services.providers.background_removal.chroma_key import ChromaKeyRemover
from app.services.providers.crypto.base import Encryptor
from app.services.providers.crypto.kms_envelope import KmsEnvelopeEncryptor
from app.services.providers.crypto.local_aes import LocalAesEncryptor
from app.services.providers.email.base import EmailProvider
from app.services.providers.email.log import LogEmailProvider
from app.services.providers.email.ses import SesEmailProvider
from app.services.providers.garment_image.base import GarmentImageProvider
from app.services.providers.garment_image.disabled import (
    DisabledGarmentImageProvider,
)
from app.services.providers.garment_image.runware import RunwareGarmentImageProvider
from app.services.providers.hash.base import PasswordHasher
from app.services.providers.hash.bcrypt import BcryptPasswordHasher
from app.services.providers.image.base import ImageStorageProvider
from app.services.providers.image.local_fs import LocalFsStorage
from app.services.providers.image.s3 import S3ImageStorage
from app.services.providers.affiliate.awin import AwinProvider
from app.services.providers.affiliate.base import AffiliateProvider
from app.services.providers.affiliate.mock import MockAffiliateProvider
from app.services.providers.payment.base import PaymentProvider
from app.services.providers.payment.mock import MockPaymentProvider
from app.services.providers.payment.stripe import StripeProvider
from app.services.providers.store.base import StoreBillingProvider
from app.services.providers.store.mock import MockStoreBillingProvider
from app.services.providers.store.real import AppleVerifier, GooglePlayClient, StoreKitPlayProvider
from app.services.providers.push.apns_fcm import ApnsFcmProvider
from app.services.providers.push.base import PushProvider
from app.services.providers.push.log import LogPushProvider
from app.services.providers.oauth.base import OAuthVerifier
from app.services.providers.oauth.real import RealOAuthVerifier
from app.services.providers.link_preview.base import LinkPreviewProvider
from app.services.providers.link_preview.http import HttpLinkPreviewProvider
from app.services.providers.weather.base import WeatherProvider
from app.services.providers.weather.caching import CachingWeatherProvider
from app.services.providers.weather.open_meteo import OpenMeteoProvider
from app.services.providers.weather.weatherkit import WeatherKitProvider

_log = structlog.get_logger("providers")


class Providers:
    def __init__(self, s: Settings) -> None:
        self.password_hasher: PasswordHasher = BcryptPasswordHasher()
        self.email: EmailProvider = self._build_email(s)
        self.oauth: OAuthVerifier | None = self._build_oauth(s)
        self.encryptor: Encryptor = self._build_encryptor(s)
        self.image_storage: ImageStorageProvider = self._build_image_storage(s)
        self.ai: AIProvider = self._build_ai(s)
        self.garment_images: GarmentImageProvider = self._build_garment_images(s)
        # Same in every env: keys out the flat backdrop the image model draws.
        self.background_remover: BackgroundRemover = ChromaKeyRemover()
        self.weather: WeatherProvider = self._build_weather(s)
        self.payment: PaymentProvider | None = self._build_payment(s)
        self.store_billing: StoreBillingProvider | None = self._build_store_billing(s)
        self.push: PushProvider | None = self._build_push(s)
        self.affiliate: AffiliateProvider = self._build_affiliate(s)
        # Same in every env: reads the product page a user pasted (Buy or
        # Skip); tests swap in the mock via dependency overrides.
        self.link_preview: LinkPreviewProvider = HttpLinkPreviewProvider()
        _log.info(
            "providers.built",
            environment=s.environment,
            password_hasher=type(self.password_hasher).__name__,
            email=type(self.email).__name__,
            oauth=type(self.oauth).__name__ if self.oauth else None,
            encryptor=type(self.encryptor).__name__,
            image_storage=type(self.image_storage).__name__,
            ai=type(self.ai).__name__,
            garment_images=type(self.garment_images).__name__,
            background_remover=type(self.background_remover).__name__,
            weather=type(getattr(self.weather, "inner", self.weather)).__name__,
            payment=type(self.payment).__name__ if self.payment else None,
            store_billing=type(self.store_billing).__name__ if self.store_billing else None,
            push=type(self.push).__name__ if self.push else None,
            affiliate=type(self.affiliate).__name__,
            link_preview=type(self.link_preview).__name__,
        )

    @staticmethod
    def _build_email(s: Settings) -> EmailProvider:
        if s.environment == "dev":
            return LogEmailProvider()
        assert s.ses_region and s.ses_from_address
        return SesEmailProvider(region=s.ses_region, from_address=s.ses_from_address)

    @staticmethod
    def _build_affiliate(s: Settings) -> AffiliateProvider:
        # Disabled affiliate keeps the mock catalog (shop stays demoable) —
        # unlike billing/push, there's no meaningful "unavailable" response
        # for the shop tab, so the mock is the degraded mode in every env.
        # Dev follows the key-presence rule: both AWIN feed keys = real feeds.
        if not s.feature_enabled("affiliate"):
            return MockAffiliateProvider()
        if s.environment == "dev" and not (s.awin_publisher_id and s.awin_feed_api_key):
            return MockAffiliateProvider()
        # Config validator guarantees both keys outside dev when enabled.
        assert s.awin_publisher_id and s.awin_feed_api_key
        return AwinProvider(
            publisher_id=s.awin_publisher_id,
            feed_api_key=s.awin_feed_api_key,
            advertiser_ids=frozenset(
                a.strip() for a in s.awin_advertiser_ids.split(",") if a.strip()
            ),
        )

    @staticmethod
    def _build_push(s: Settings) -> PushProvider | None:
        if s.environment == "dev":
            return LogPushProvider()
        if not s.feature_enabled("push"):
            return None  # notify_user fan-out becomes a logged no-op
        # Config validator guarantees the credentials when push is enabled.
        assert s.fcm_credentials_json
        return ApnsFcmProvider(fcm_credentials_json=s.fcm_credentials_json)

    @staticmethod
    def _build_store_billing(s: Settings) -> StoreBillingProvider | None:
        # Dev keeps the mock unless the full key set is present (same rule as
        # Stripe); elsewhere `iap` disabled ⇒ the routes answer 400
        # iap_unavailable.
        keys = (
            s.apple_bundle_id
            and s.apple_root_ca_g3_pem
            and s.google_play_package
            and s.google_play_service_account_json
        )
        if s.environment == "dev" and not keys:
            return MockStoreBillingProvider()
        if not s.feature_enabled("iap"):
            return None
        assert keys  # the config validator guarantees them
        return StoreKitPlayProvider(
            apple=AppleVerifier(bundle_id=s.apple_bundle_id, root_ca_pem=s.apple_root_ca_g3_pem),
            google=GooglePlayClient(
                package=s.google_play_package,
                service_account_json=s.google_play_service_account_json,
            ),
        )

    @staticmethod
    def _build_payment(s: Settings) -> PaymentProvider | None:
        # Key-presence selection in dev, same rule as OAuth: a keyless dev
        # .env keeps the mock lifecycle; the full sandbox key set turns the
        # real StripeProvider on for local end-to-end billing (webhooks via
        # `stripe listen`).
        if s.environment == "dev" and not (
            s.stripe_api_key
            and s.stripe_price_id_pro_monthly
            and s.stripe_price_id_pro_yearly
        ):
            return MockPaymentProvider()
        if not s.feature_enabled("billing"):
            return None  # billing routes answer 400 billing_unavailable
        # Config validator guarantees the Stripe keys when billing is enabled.
        assert s.stripe_api_key and s.stripe_price_id_pro_monthly and s.stripe_price_id_pro_yearly
        return StripeProvider(
            api_key=s.stripe_api_key,
            price_ids={
                "pro_monthly": s.stripe_price_id_pro_monthly,
                "pro_yearly": s.stripe_price_id_pro_yearly,
            },
            portal_return_url=s.stripe_portal_return_url,
            environment=s.environment,
        )

    @staticmethod
    def _build_oauth(s: Settings) -> OAuthVerifier | None:
        # Key-presence selection in every environment, dev included: a dev
        # .env without client IDs keeps OAuth off (400 oauth_unavailable),
        # adding GOOGLE_CLIENT_ID/APPLE_CLIENT_ID turns the real verifier on.
        # In tbd/prd the config validator guarantees the client ID is present
        # for every enabled provider; a disabled side gets no audience and its
        # sign-in answers 400 oauth_unavailable.
        apple = s.apple_client_id if s.feature_enabled("apple_login") else None
        google = s.google_client_id if s.feature_enabled("google_login") else None
        if not apple and not google:
            return None
        return RealOAuthVerifier(apple_client_id=apple, google_client_id=google)

    @staticmethod
    def _build_encryptor(s: Settings) -> Encryptor:
        if s.environment == "dev":
            assert s.measurement_dek_dev  # config validator guarantees this
            return LocalAesEncryptor(s.measurement_dek_dev)
        assert s.kms_key_id
        return KmsEnvelopeEncryptor(key_id=s.kms_key_id, region=s.aws_region)

    @staticmethod
    def _build_image_storage(s: Settings) -> ImageStorageProvider:
        if s.environment == "dev":
            from pathlib import Path
            return LocalFsStorage(
                root=Path(s.local_image_dir),
                base_url=s.local_image_base_url,
            )
        assert s.image_bucket
        return S3ImageStorage(
            bucket=s.image_bucket,
            region=s.aws_region,
            cdn_base_url=s.image_cdn_base_url,
        )

    @staticmethod
    def _build_ai(s: Settings) -> AIProvider:
        if s.anthropic_api_key:
            base: AIProvider = AnthropicProvider(
                s.anthropic_api_key,
                text_model=s.ai_text_model,
                vision_model=s.ai_vision_model,
                text_effort=s.ai_text_effort,
            )
            # Wrap real Anthropic calls in the analyze_image cache (§5.1).
            if s.ai_cache_enabled:
                return CachingAIProvider(base)
            return base
        if s.environment == "dev":
            return MockAIProvider()
        # Unreachable: config validator requires ANTHROPIC_API_KEY in tbd/prd.
        raise RuntimeError("ANTHROPIC_API_KEY is required outside dev")

    @staticmethod
    def _build_garment_images(s: Settings) -> GarmentImageProvider:
        # Key presence decides, in every env: no key = photos as uploaded.
        if s.runware_api_key:
            return RunwareGarmentImageProvider(
                s.runware_api_key, model=s.garment_image_model
            )
        return DisabledGarmentImageProvider()

    @staticmethod
    def _build_weather(s: Settings) -> WeatherProvider:
        # Config validator requires WeatherKit outside dev; dev without the keys
        # uses Open-Meteo (free for non-commercial use only).
        if s.weatherkit_configured:
            inner: WeatherProvider = WeatherKitProvider(
                team_id=s.weatherkit_team_id,  # type: ignore[arg-type]
                service_id=s.weatherkit_service_id,  # type: ignore[arg-type]
                key_id=s.weatherkit_key_id,  # type: ignore[arg-type]
                private_key=s.weatherkit_private_key,  # type: ignore[arg-type]
            )
        else:
            inner = OpenMeteoProvider()
        return CachingWeatherProvider(inner)


providers = Providers(settings)
