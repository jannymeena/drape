from app.core.providers import providers
from app.services.providers.link_preview.base import LinkPreviewProvider
from app.services.providers.ai.base import AIProvider
from app.services.providers.background_removal.base import BackgroundRemover
from app.services.providers.crypto.base import Encryptor
from app.services.providers.email.base import EmailProvider
from app.services.providers.garment_image.base import GarmentImageProvider
from app.services.providers.hash.base import PasswordHasher
from app.services.providers.image.base import ImageStorageProvider
from app.services.providers.oauth.base import OAuthVerifier
from app.services.providers.affiliate.base import AffiliateProvider
from app.services.providers.payment.base import PaymentProvider
from app.services.providers.store.base import StoreBillingProvider
from app.services.providers.push.base import PushProvider
from app.services.providers.weather.base import WeatherProvider


def get_password_hasher() -> PasswordHasher:
    return providers.password_hasher


def get_email_provider() -> EmailProvider:
    return providers.email


def get_oauth_verifier() -> OAuthVerifier | None:
    return providers.oauth


def get_encryptor() -> Encryptor:
    return providers.encryptor


def get_image_storage() -> ImageStorageProvider:
    return providers.image_storage


def get_ai_provider() -> AIProvider:
    return providers.ai


def get_garment_image_provider() -> GarmentImageProvider:
    return providers.garment_images


def get_background_remover() -> BackgroundRemover:
    return providers.background_remover


def get_weather_provider() -> WeatherProvider:
    return providers.weather


def get_payment_provider() -> PaymentProvider | None:
    return providers.payment


def get_store_billing_provider() -> StoreBillingProvider | None:
    return providers.store_billing


def get_push_provider() -> PushProvider | None:
    return providers.push


def get_affiliate_provider() -> AffiliateProvider:
    return providers.affiliate


def get_link_preview_provider() -> LinkPreviewProvider:
    return providers.link_preview
