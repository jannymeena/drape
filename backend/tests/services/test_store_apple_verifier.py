"""AppleVerifier against a locally made chain shaped like Apple's (root →
intermediate with Apple's intermediate OID → leaf with the leaf OID): the
chain must end at the configured root, carry the OIDs, and the leaf must
sign the JWS."""
from __future__ import annotations

import base64
from datetime import datetime, timedelta, timezone

import jwt
import pytest
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import NameOID

from app.services.providers.store.base import StoreBillingError
from app.services.providers.store.real import AppleVerifier


def _cert(name, key, issuer_name, issuer_key, *, ca, oid=None):
    now = datetime.now(timezone.utc)
    b = (
        x509.CertificateBuilder()
        .subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, name)]))
        .issuer_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, issuer_name)]))
        .public_key(key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - timedelta(days=1))
        .not_valid_after(now + timedelta(days=30))
        .add_extension(x509.BasicConstraints(ca=ca, path_length=None), critical=True)
    )
    if oid:
        b = b.add_extension(x509.UnrecognizedExtension(x509.ObjectIdentifier(oid), b"\x05\x00"), False)
    return b.sign(issuer_key, hashes.SHA256())


def _chain():
    root_k, int_k, leaf_k = (ec.generate_private_key(ec.SECP256R1()) for _ in range(3))
    root = _cert("Root", root_k, "Root", root_k, ca=True)
    inter = _cert("Inter", int_k, "Root", root_k, ca=True, oid="1.2.840.113635.100.6.2.1")
    leaf = _cert("Leaf", leaf_k, "Inter", int_k, ca=False, oid="1.2.840.113635.100.6.11.1")
    return root, inter, leaf, leaf_k


def _jws(payload, chain, key):
    x5c = [base64.b64encode(c.public_bytes(serialization.Encoding.DER)).decode() for c in chain]
    return jwt.encode(payload, key, algorithm="ES256", headers={"x5c": x5c})


PAYLOAD = {
    "bundleId": "style.zoura.app",
    "originalTransactionId": "2000000123",
    "productId": "zoura_pro_monthly",
    "expiresDate": int((datetime.now(timezone.utc) + timedelta(days=3)).timestamp() * 1000),
    "appAccountToken": "00000000-0000-0000-0000-000000000001",
    "offerDiscountType": "FREE_TRIAL",
    "environment": "Sandbox",
}


def _verifier(root):
    return AppleVerifier(
        bundle_id="style.zoura.app",
        root_ca_pem=root.public_bytes(serialization.Encoding.PEM).decode(),
    )


def test_a_valid_chain_verifies():
    root, inter, leaf, leaf_k = _chain()
    v = _verifier(root)
    tx = v.transaction(v.decode(_jws(PAYLOAD, [leaf, inter, root], leaf_k)))
    assert tx.store_id == "2000000123" and tx.status == "active" and tx.in_trial
    assert tx.environment == "sandbox" and str(tx.user_id).endswith("1")


def test_a_chain_to_another_root_is_refused():
    root, inter, leaf, leaf_k = _chain()
    other_root, *_ = _chain()
    with pytest.raises(StoreBillingError):
        _verifier(other_root).decode(_jws(PAYLOAD, [leaf, inter, root], leaf_k))


def test_a_jws_signed_by_another_key_is_refused():
    root, inter, leaf, _ = _chain()
    with pytest.raises(StoreBillingError):
        _verifier(root).decode(_jws(PAYLOAD, [leaf, inter, root], ec.generate_private_key(ec.SECP256R1())))


def test_another_apps_purchase_is_refused():
    root, inter, leaf, leaf_k = _chain()
    v = _verifier(root)
    with pytest.raises(StoreBillingError):
        v.transaction(v.decode(_jws({**PAYLOAD, "bundleId": "x"}, [leaf, inter, root], leaf_k)))
