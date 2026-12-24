#!/usr/bin/env python3
"""Regenerate and verify device-link device-auth identity vectors.

Deterministic reference: RFC 6979 A.2.5 (P-256, SHA-256) test private key.
This script recomputes the public key, digests and deterministic DER signatures
and asserts they match `docs/device-link-v1.vectors.json` (identity_vectors +
frames[challenge_bind]).

Usage:
    pip install ecdsa
    python tools/gen_device_auth_vectors.py        # verify (exit 0 on match)
    python tools/gen_device_auth_vectors.py --emit  # print the JSON block

No network access; only local computation.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

PRIV_HEX = "c9afa9d845ba75166b5c215767b1d6934e50c3db36e89b127b8a622b120f6721"
NONCE = "00112233445566778899aabbccddeeff"
CTX = "bind"
PREIMAGE_PROTO = f"dlink-auth-v1\n{NONCE}\n{CTX}"
CHALLENGE_RAW = (
    '{"v":1,"t":"challenge","m":"1a2b3c4d","d":{"nonce":"'
    + NONCE
    + '","ctx":"'
    + CTX
    + '"}}\n'
)


def compute():
    try:
        import ecdsa
        from ecdsa import SigningKey, NIST256p
        from ecdsa.util import sigencode_der
    except ImportError:
        print("need python-ecdsa: pip install ecdsa", file=sys.stderr)
        raise SystemExit(2)

    x = int(PRIV_HEX, 16)
    sk = SigningKey.from_secret_exponent(x, curve=NIST256p, hashfunc=hashlib.sha256)
    pt = sk.get_verifying_key().pubkey.point
    pub = b"\x04" + int(pt.x()).to_bytes(32, "big") + int(pt.y()).to_bytes(32, "big")

    def digest_of(msg: bytes) -> bytes:
        return hashlib.sha256(msg).digest()

    d_sample = digest_of(b"sample")
    sig_sample = sk.sign_digest_deterministic(d_sample, hashfunc=hashlib.sha256,
                                              sigencode=sigencode_der)
    d_proto = digest_of(PREIMAGE_PROTO.encode())
    sig_proto = sk.sign_digest_deterministic(d_proto, hashfunc=hashlib.sha256,
                                             sigencode=sigencode_der)

    block = {
        "note": ("设备凭证（ADR 0017 D3）：ECDSA P-256 + SHA-256，DER 签名，RFC6979 确定性 k。"
                 "使用 RFC 6979 A.2.5 的 P-256 测试私钥，签名跨实现可复现。该私钥仅用于测试，非机密。"),
        "algo": "ecdsa-p256-sha256",
        "privkey_test_hex": PRIV_HEX,
        "pubkey_uncompressed_hex": pub.hex(),
        "digest_rule": "sha256(preimage) ; preimage = ASCII 'dlink-auth-v1\\n' + nonce_hex_lower + '\\n' + ctx",
        "sign_rule": "sig = ECDSA-P256-SHA256(digest)，DER 编码，RFC6979 确定性 k",
        "cases": [
            {
                "id": "rfc6979_sample",
                "preimage_ascii": "sample",
                "digest_hex": d_sample.hex(),
                "expected_der_hex": sig_sample.hex(),
            },
            {
                "id": "protocol_bind",
                "nonce_hex": NONCE,
                "ctx": CTX,
                "preimage_ascii": PREIMAGE_PROTO,
                "digest_hex": d_proto.hex(),
                "expected_der_hex": sig_proto.hex(),
            },
        ],
    }
    return block


def main() -> int:
    here = Path(__file__).resolve().parent.parent
    vectors_path = here / "docs" / "device-link-v1.vectors.json"
    block = compute()

    parser = argparse.ArgumentParser()
    parser.add_argument("--emit", action="store_true", help="print JSON block only")
    args = parser.parse_args()
    if args.emit:
        print(json.dumps(block, ensure_ascii=False, indent=2))
        return 0

    doc = json.loads(vectors_path.read_text(encoding="utf-8"))
    ok = True
    if doc.get("identity_vectors") != block:
        ok = False
        print("MISMATCH: identity_vectors differs from recomputation", file=sys.stderr)
    frames = {f["id"]: f["raw"] for f in doc.get("frames", [])}
    if frames.get("challenge_bind") != CHALLENGE_RAW:
        ok = False
        print("MISMATCH: frames[challenge_bind]", file=sys.stderr)

    if not ok:
        return 1
    print("OK: identity_vectors + challenge_bind match recomputation")
    print("pubkey =", block["pubkey_uncompressed_hex"])
    for c in block["cases"]:
        print(f"  {c['id']}: der={c['expected_der_hex'][:24]}… ({len(c['expected_der_hex'])//2}B)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
