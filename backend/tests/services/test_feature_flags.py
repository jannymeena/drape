"""DISABLED_FEATURES — per-feature switches (apple_login, google_login, billing, push, affiliate).

Covers the whole flag matrix: disabled features skip startup key validation,
enabled ones still fail fast when their key is missing, unknown names refuse
to boot, and the provider container wires only the enabled sides.
"""
from __future__ import annotations

import asyncio

import pytest
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec
from pydantic import ValidationError

from app.core.config import Settings
from app.core.providers import Providers
from app.services.providers.oauth.base import OAuthVerificationError
from app.services.providers.payment.stripe import StripeProvider


# Providers() parses the WeatherKit key at construction, so it must be real.
_WEATHERKIT_PEM = (
    ec.generate_private_key(ec.SECP256R1())
    .private_bytes(
        serialization.Encoding.PEM,
        serialization.PrivateFormat.PKCS8,
        serialization.NoEncryption(),
    )
    .decode()
)


def _self_signed_pem() -> str:
    """A stand-in for Apple Root CA - G3 (the store provider parses it)."""
    from datetime import datetime, timedelta, timezone

    from cryptography import x509
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.x509.oid import NameOID

    key = ec.generate_private_key(ec.SECP256R1())
    name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "Test Root")])
    now = datetime.now(timezone.utc)
    cert = (
        x509.CertificateBuilder()
        .subject_name(name)
        .issuer_name(name)
        .public_key(key.public_key())
        .serial_number(1)
        .not_valid_before(now)
        .not_valid_after(now + timedelta(days=1))
        .sign(key, hashes.SHA256())
    )
    return cert.public_bytes(serialization.Encoding.PEM).decode()


_APPLE_ROOT_PEM = _self_signed_pem()


def _tbd_settings(**overrides) -> Settings:
    """A fully-provisioned tbd Settings; tests knock out the piece under test.

    `_env_file=None` + explicit kwargs keep the real dev .env and process env
    out of the picture (init kwargs take precedence in pydantic-settings).
    """
    base: dict = dict(
        _env_file=None,
        environment="tbd",
        jwt_secret="x" * 64,
        anthropic_api_key="test-key",
        ses_region="ca-central-1",
        ses_from_address="no-reply@zoura.style",
        kms_key_id="arn:aws:kms:ca-central-1:000000000000:key/test",
        image_bucket="drape-test-images",
        weatherkit_team_id="TEAM123456",
        weatherkit_service_id="style.zoura.weatherkit",
        weatherkit_key_id="KEY1234567",
        weatherkit_private_key=_WEATHERKIT_PEM,
        apple_client_id="style.zoura.mobile",
        google_client_id="ios.apps.googleusercontent.com",
        stripe_api_key="sk_test_x",
        stripe_webhook_secret="whsec_x",
        stripe_price_id_pro_monthly="price_m",
        stripe_price_id_pro_yearly="price_y",
        apple_bundle_id="style.zoura.app",
        apple_root_ca_g3_pem=_APPLE_ROOT_PEM,
        google_play_package="style.zoura.app",
        google_play_service_account_json='{"client_email": "e@p.iam", "private_key": "x"}',
        google_rtdn_token="rtdn",
        fcm_credentials_json=(
            '{"project_id": "p", "client_email": "e@p.iam", '
            '"private_key": "pem", "token_uri": "https://t"}'
        ),
        awin_publisher_id="123456",
        awin_feed_api_key="feed_x",
    )
    base.update(overrides)
    return Settings(**base)


# ---------------------------------------------------------------------------
# Startup validation
# ---------------------------------------------------------------------------


def test_tbd_boots_without_oauth_keys_when_both_disabled():
    s = _tbd_settings(
        disabled_features="apple_login,google_login",
        apple_client_id=None,
        google_client_id=None,
    )
    assert not s.feature_enabled("apple_login")
    assert not s.feature_enabled("google_login")


def test_tbd_still_requires_client_id_when_enabled():
    with pytest.raises(ValidationError, match="APPLE_CLIENT_ID"):
        _tbd_settings(apple_client_id=None)
    with pytest.raises(ValidationError, match="GOOGLE_CLIENT_ID"):
        _tbd_settings(google_client_id=None)


def test_flags_are_independent_per_provider():
    # Apple off (no key needed), Google on (key still enforced).
    s = _tbd_settings(disabled_features="apple_login", apple_client_id=None)
    assert not s.feature_enabled("apple_login")
    assert s.feature_enabled("google_login")
    with pytest.raises(ValidationError, match="GOOGLE_CLIENT_ID"):
        _tbd_settings(
            disabled_features="apple_login", apple_client_id=None, google_client_id=None
        )


def test_unknown_feature_name_refuses_to_boot():
    with pytest.raises(ValidationError, match="Unknown feature"):
        _tbd_settings(disabled_features="aple_login")  # typo guard


def test_billing_disabled_boots_without_stripe_keys():
    s = _tbd_settings(
        disabled_features="billing",
        stripe_api_key=None,
        stripe_webhook_secret=None,
        stripe_price_id_pro_monthly=None,
        stripe_price_id_pro_yearly=None,
    )
    assert not s.feature_enabled("billing")


def test_billing_enabled_requires_all_stripe_keys():
    for key in (
        "stripe_api_key",
        "stripe_webhook_secret",
        "stripe_price_id_pro_monthly",
        "stripe_price_id_pro_yearly",
    ):
        with pytest.raises(ValidationError, match=key.upper()):
            _tbd_settings(**{key: None})


def test_push_disabled_boots_without_fcm_credentials():
    s = _tbd_settings(disabled_features="push", fcm_credentials_json=None)
    assert not s.feature_enabled("push")


def test_push_enabled_requires_fcm_credentials():
    with pytest.raises(ValidationError, match="FCM_CREDENTIALS_JSON"):
        _tbd_settings(fcm_credentials_json=None)


def test_affiliate_disabled_boots_without_awin_keys():
    s = _tbd_settings(
        disabled_features="affiliate", awin_publisher_id=None, awin_feed_api_key=None
    )
    assert not s.feature_enabled("affiliate")


def test_affiliate_enabled_requires_awin_publisher_id():
    with pytest.raises(ValidationError, match="AWIN_PUBLISHER_ID"):
        _tbd_settings(awin_publisher_id=None)


def test_affiliate_enabled_requires_awin_feed_key():
    with pytest.raises(ValidationError, match="AWIN_FEED_API_KEY"):
        _tbd_settings(awin_feed_api_key=None)


def test_whitespace_and_trailing_commas_tolerated():
    s = _tbd_settings(disabled_features=" apple_login , ", apple_client_id=None)
    assert not s.feature_enabled("apple_login")


def test_default_is_everything_enabled():
    s = _tbd_settings()
    assert s.feature_enabled("apple_login")
    assert s.feature_enabled("google_login")


# ---------------------------------------------------------------------------
# Provider wiring
# ---------------------------------------------------------------------------


def test_both_disabled_wires_no_verifier():
    s = _tbd_settings(
        disabled_features="apple_login,google_login",
        apple_client_id=None,
        google_client_id=None,
    )
    assert Providers._build_oauth(s) is None


def test_one_disabled_side_answers_unavailable_other_stays_wired():
    s = _tbd_settings(disabled_features="apple_login", apple_client_id=None)
    verifier = Providers._build_oauth(s)
    assert verifier is not None
    with pytest.raises(OAuthVerificationError) as exc_info:
        asyncio.run(verifier.verify_apple("any-token"))
    assert exc_info.value.code == "oauth_unavailable"
    # Google side kept its audience — a bogus token fails verification,
    # not availability.
    with pytest.raises(OAuthVerificationError) as exc_info:
        asyncio.run(verifier.verify_google("not-a-jwt"))
    assert exc_info.value.code == "oauth_invalid_token"


def test_dev_without_keys_wires_no_oauth():
    s = Settings(_env_file=None, environment="dev", measurement_dek_dev="ZGV2LWtleQ==")
    assert Providers._build_oauth(s) is None


def test_dev_with_google_key_wires_real_verifier():
    # Key presence turns real OAuth on in dev too — same selection as tbd/prd.
    s = Settings(
        _env_file=None,
        environment="dev",
        measurement_dek_dev="ZGV2LWtleQ==",
        google_client_id="test-client-id.apps.googleusercontent.com",
    )
    verifier = Providers._build_oauth(s)
    assert verifier is not None
    # The keyless Apple side answers unavailable, not invalid.
    with pytest.raises(OAuthVerificationError) as exc_info:
        asyncio.run(verifier.verify_apple("any-token"))
    assert exc_info.value.code == "oauth_unavailable"


def test_billing_disabled_wires_no_payment_provider():
    s = _tbd_settings(disabled_features="billing")
    assert Providers._build_payment(s) is None


def test_billing_enabled_wires_stripe_with_price_map():
    provider = Providers._build_payment(_tbd_settings())
    assert isinstance(provider, StripeProvider)
    assert provider._price_ids == {"pro_monthly": "price_m", "pro_yearly": "price_y"}


def test_dev_without_stripe_keys_keeps_mock_payment():
    s = Settings(
        _env_file=None,
        environment="dev",
        measurement_dek_dev="ZGV2LWtleQ==",
        disabled_features="billing",
    )
    provider = Providers._build_payment(s)
    assert type(provider).__name__ == "MockPaymentProvider"


def test_dev_with_stripe_keys_wires_real_provider():
    # Key presence turns real (sandbox) billing on in dev too — same
    # selection rule as OAuth.
    s = Settings(
        _env_file=None,
        environment="dev",
        measurement_dek_dev="ZGV2LWtleQ==",
        stripe_api_key="sk_test_x",
        stripe_price_id_pro_monthly="price_m",
        stripe_price_id_pro_yearly="price_y",
    )
    provider = Providers._build_payment(s)
    assert isinstance(provider, StripeProvider)


def test_dev_with_stripe_keys_but_billing_disabled_wires_none():
    # The explicit off-switch still wins over key presence.
    s = Settings(
        _env_file=None,
        environment="dev",
        measurement_dek_dev="ZGV2LWtleQ==",
        disabled_features="billing",
        stripe_api_key="sk_test_x",
        stripe_price_id_pro_monthly="price_m",
        stripe_price_id_pro_yearly="price_y",
    )
    assert Providers._build_payment(s) is None


def test_push_disabled_wires_none_and_fanout_noops():
    s = _tbd_settings(disabled_features="push", fcm_credentials_json=None)
    assert Providers._build_push(s) is None


def test_push_enabled_wires_fcm():
    provider = Providers._build_push(_tbd_settings())
    assert type(provider).__name__ == "ApnsFcmProvider"


def test_affiliate_disabled_keeps_mock_catalog_in_tbd():
    # Unlike billing/push there's no "unavailable" mode — the shop tab keeps
    # working against the mock catalog.
    s = _tbd_settings(
        disabled_features="affiliate", awin_publisher_id=None, awin_feed_api_key=None
    )
    assert type(Providers._build_affiliate(s)).__name__ == "MockAffiliateProvider"


def test_affiliate_enabled_wires_awin():
    provider = Providers._build_affiliate(_tbd_settings())
    assert type(provider).__name__ == "AwinProvider"


def test_dev_keeps_log_push_regardless_of_flags():
    s = Settings(
        _env_file=None,
        environment="dev",
        measurement_dek_dev="ZGV2LWtleQ==",
        disabled_features="push",
    )
    assert type(Providers._build_push(s)).__name__ == "LogPushProvider"


def test_iap_disabled_boots_without_store_keys_and_wires_none():
    s = _tbd_settings(
        disabled_features="iap",
        apple_bundle_id=None,
        apple_root_ca_g3_pem=None,
        google_play_package=None,
        google_play_service_account_json=None,
        google_rtdn_token=None,
    )
    assert Providers._build_store_billing(s) is None


def test_iap_enabled_needs_its_keys_and_wires_the_stores():
    with pytest.raises(ValidationError, match="APPLE_ROOT_CA_G3_PEM"):
        _tbd_settings(apple_root_ca_g3_pem=None)
    from app.services.providers.store.real import StoreKitPlayProvider

    assert isinstance(Providers._build_store_billing(_tbd_settings()), StoreKitPlayProvider)
