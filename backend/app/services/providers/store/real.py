"""App Store + Google Play verification, over raw httpx / PyJWT /
cryptography (no store SDKs).

Apple: the app sends the transaction's JWS (StoreKit 2 `jwsRepresentation`);
notifications arrive as a signed payload. Both are verified the same way —
the x5c chain must end at Apple Root CA - G3 (configured, never taken from
the request), the intermediate and leaf carry Apple's marker OIDs, every
certificate is in date, and the leaf's key signs the JWS (ES256).

Google: the app sends the purchase token; the Play Developer API
(`purchases.subscriptionsv2`) says what it is, with a service-account token
(JWT bearer grant). New purchases are acknowledged — Google refunds
unacknowledged ones after three days. RTDN messages carry only the token, so
they re-read the subscription the same way.
"""
from __future__ import annotations

import base64
import json
import time
from datetime import datetime, timezone
from typing import Optional
from uuid import UUID

import httpx
import jwt
from cryptography import x509
from cryptography.hazmat.primitives.asymmetric import ec

from app.services.providers.store.base import (
    Platform,
    StoreBillingError,
    StoreBillingProvider,
    StoreTransaction,
)

_APPLE_LEAF_OID = x509.ObjectIdentifier("1.2.840.113635.100.6.11.1")
_APPLE_INTERMEDIATE_OID = x509.ObjectIdentifier("1.2.840.113635.100.6.2.1")
_PLAY = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications"
_PLAY_SCOPE = "https://www.googleapis.com/auth/androidpublisher"


def _ms(value) -> Optional[datetime]:
    return datetime.fromtimestamp(int(value) / 1000, tz=timezone.utc) if value else None


def _uuid(value) -> Optional[UUID]:
    try:
        return UUID(str(value)) if value else None
    except ValueError:
        return None


class AppleVerifier:
    def __init__(self, *, bundle_id: str, root_ca_pem: str) -> None:
        self._bundle_id = bundle_id
        self._root = x509.load_pem_x509_certificate(root_ca_pem.encode())

    @staticmethod
    def _signed_by(cert: x509.Certificate, issuer: x509.Certificate) -> None:
        key = issuer.public_key()
        assert isinstance(key, ec.EllipticCurvePublicKey)
        key.verify(
            cert.signature,
            cert.tbs_certificate_bytes,
            ec.ECDSA(cert.signature_hash_algorithm),
        )

    def decode(self, jws: str) -> dict:
        """The verified JWS payload; raises invalid_purchase otherwise."""
        try:
            header = jwt.get_unverified_header(jws)
            chain = [
                x509.load_der_x509_certificate(base64.b64decode(c)) for c in header["x5c"]
            ]
            leaf, intermediate, root = chain[0], chain[1], chain[-1]
            if root.fingerprint(root.signature_hash_algorithm) != self._root.fingerprint(
                self._root.signature_hash_algorithm
            ):
                raise ValueError("chain doesn't end at Apple Root CA - G3")
            now = datetime.now(timezone.utc)
            for cert in chain:
                if not (cert.not_valid_before_utc <= now <= cert.not_valid_after_utc):
                    raise ValueError("certificate out of date")
            intermediate.extensions.get_extension_for_oid(_APPLE_INTERMEDIATE_OID)
            leaf.extensions.get_extension_for_oid(_APPLE_LEAF_OID)
            self._signed_by(intermediate, self._root)
            self._signed_by(leaf, intermediate)
            return jwt.decode(jws, key=leaf.public_key(), algorithms=["ES256"])
        except Exception as exc:  # noqa: BLE001 — any failure = not Apple's
            raise StoreBillingError("invalid_purchase", "Purchase couldn't be verified.") from exc

    def transaction(self, payload: dict, *, renewal: Optional[dict] = None,
                    grace: bool = False) -> StoreTransaction:
        if payload.get("bundleId") != self._bundle_id:
            raise StoreBillingError("invalid_purchase", "Purchase is for another app.")
        expires = _ms(payload.get("expiresDate"))
        now = datetime.now(timezone.utc)
        if payload.get("revocationDate"):
            status = "revoked"
        elif expires is not None and expires > now:
            status = "active"
        else:
            status = "grace" if grace else "expired"
        return StoreTransaction(
            platform="apple",
            store_id=str(payload["originalTransactionId"]),
            product_id=payload["productId"],
            user_id=_uuid(payload.get("appAccountToken")),
            status=status,
            expires_at=expires,
            in_trial=payload.get("offerDiscountType") == "FREE_TRIAL",
            auto_renew=bool((renewal or {}).get("autoRenewStatus", 1)),
            environment="sandbox" if payload.get("environment") == "Sandbox" else "production",
        )


class GooglePlayClient:
    def __init__(self, *, package: str, service_account_json: str) -> None:
        self._package = package
        self._sa = json.loads(service_account_json)
        self._token: Optional[str] = None
        self._token_exp = 0.0

    async def _access_token(self, client: httpx.AsyncClient) -> str:
        if self._token and time.time() < self._token_exp - 60:
            return self._token
        now = int(time.time())
        assertion = jwt.encode(
            {
                "iss": self._sa["client_email"],
                "scope": _PLAY_SCOPE,
                "aud": self._sa.get("token_uri", "https://oauth2.googleapis.com/token"),
                "iat": now,
                "exp": now + 3600,
            },
            self._sa["private_key"],
            algorithm="RS256",
        )
        r = await client.post(
            self._sa.get("token_uri", "https://oauth2.googleapis.com/token"),
            data={"grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer", "assertion": assertion},
        )
        r.raise_for_status()
        body = r.json()
        self._token = body["access_token"]
        self._token_exp = time.time() + int(body.get("expires_in", 3600))
        return self._token

    async def subscription(self, token: str) -> StoreTransaction:
        try:
            async with httpx.AsyncClient(timeout=15) as client:
                headers = {"Authorization": f"Bearer {await self._access_token(client)}"}
                r = await client.get(
                    f"{_PLAY}/{self._package}/purchases/subscriptionsv2/tokens/{token}",
                    headers=headers,
                )
                if r.status_code in (400, 404, 410):
                    raise StoreBillingError("invalid_purchase", "Google Play doesn't know this purchase.")
                r.raise_for_status()
                sub = r.json()
                item = (sub.get("lineItems") or [{}])[0]
                product_id = item.get("productId", "")
                if sub.get("acknowledgementState") == "ACKNOWLEDGEMENT_STATE_PENDING" and product_id:
                    ack = await client.post(
                        f"{_PLAY}/{self._package}/purchases/subscriptions/{product_id}"
                        f"/tokens/{token}:acknowledge",
                        headers=headers,
                        json={},
                    )
                    ack.raise_for_status()
        except StoreBillingError:
            raise
        except (httpx.HTTPError, KeyError, ValueError) as exc:
            raise StoreBillingError("store_unavailable", "Google Play couldn't be reached.") from exc

        expires = (
            datetime.fromisoformat(item["expiryTime"].replace("Z", "+00:00"))
            if item.get("expiryTime")
            else None
        )
        state = sub.get("subscriptionState", "")
        now = datetime.now(timezone.utc)
        if state == "SUBSCRIPTION_STATE_IN_GRACE_PERIOD":
            status = "grace"
        elif state in ("SUBSCRIPTION_STATE_ACTIVE", "SUBSCRIPTION_STATE_CANCELED") and (
            expires is not None and expires > now
        ):
            status = "active"  # canceled = won't renew, still paid up
        else:
            status = "expired"
        offer = item.get("offerDetails") or {}
        in_trial = "trial" in (offer.get("offerId") or "").lower() or "trial" in [
            t.lower() for t in offer.get("offerTags") or []
        ]
        return StoreTransaction(
            platform="google",
            store_id=token,
            product_id=product_id,
            user_id=_uuid(
                (sub.get("externalAccountIdentifiers") or {}).get("obfuscatedExternalAccountId")
            ),
            status=status,
            expires_at=expires,
            in_trial=in_trial,
            auto_renew=bool((item.get("autoRenewingPlan") or {}).get("autoRenewEnabled")),
            environment="sandbox" if "testPurchase" in sub else "production",
        )


class StoreKitPlayProvider(StoreBillingProvider):
    def __init__(self, *, apple: AppleVerifier, google: GooglePlayClient) -> None:
        self._apple = apple
        self._google = google

    async def verify(self, *, platform: Platform, product_id: str, token: str) -> StoreTransaction:
        if platform == "apple":
            tx = self._apple.transaction(self._apple.decode(token))
        else:
            tx = await self._google.subscription(token)
        if tx.product_id != product_id:
            raise StoreBillingError("invalid_purchase", "Product doesn't match the purchase.")
        return tx

    async def apple_notification(self, signed_payload: str) -> Optional[StoreTransaction]:
        note = self._apple.decode(signed_payload)
        data = note.get("data") or {}
        signed_tx = data.get("signedTransactionInfo")
        if not signed_tx:
            return None  # TEST and friends
        renewal = (
            self._apple.decode(data["signedRenewalInfo"]) if data.get("signedRenewalInfo") else None
        )
        grace = note.get("notificationType") == "DID_FAIL_TO_RENEW" and note.get("subtype") == "GRACE_PERIOD"
        return self._apple.transaction(self._apple.decode(signed_tx), renewal=renewal, grace=grace)

    async def google_notification(self, message: dict) -> Optional[StoreTransaction]:
        token = (message.get("subscriptionNotification") or {}).get("purchaseToken")
        return await self._google.subscription(token) if token else None
