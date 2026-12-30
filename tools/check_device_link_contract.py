#!/usr/bin/env python3
"""Check device-link-v1 constants across the device/companion repositories.

The canonical values come from ImartOS/docs/device-link-v1.md (v1.1). Every
implementation repeats the D-class constants by design; this script fails when
one copy drifts.

Usage (from the ImartOS repository root):
    python tools/check_device_link_contract.py
    python tools/check_device_link_contract.py \\
        --repo planetx=C:/ServBay/www/PlanetX-harmony

Repositories that cannot be found are reported as SKIP unless --require-all is
given. Exit code is 0 only when every executed check passes.
"""

from __future__ import annotations

import argparse
import hashlib
import re
import sys
from dataclasses import dataclass
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent

CANONICAL = {
    "proto": 1,
    "service": "f037f70b-31a1-4734-864f-bf17913f39bc",
    "rx": "0c289b39-d3e3-46e2-99e0-a8f1f5a0d555",
    "tx": "02536e6f-96a2-4efb-91ae-d133d27a084e",
    "frame_max": 1024,
    "terminator": 0x0A,
    "partial_timeout_ms": 2000,
    "min_mtu": 64,
    "hello_timeout_ms": 10000,
    "ping_interval_ms": 10000,
    "ping_miss_limit": 3,
    "max_faults": 3,
    "headline_max": 24,
    "line_max": 20,
    "max_lines": 3,
    "ttl_min": 30,
    "ttl_max": 600,
    "name_prefix": "Passport-",
}

ERROR_CODES = [
    "PROTO_UNSUPPORTED",
    "MTU_TOO_SMALL",
    "FRAME_TOO_LARGE",
    "BAD_JSON",
    "UNKNOWN_TYPE",
    "NOT_READY",
    "BUSY",
]


@dataclass
class ValueCheck:
    label: str
    rel_path: str
    pattern: str
    expected: object


@dataclass
class ContainsCheck:
    label: str
    rel_path: str
    needle: str


@dataclass
class VectorsCheck:
    label: str
    rel_path: str
    canonical_rel_path: str


def value_checks_ets(prefix: str) -> list[ValueCheck]:
    base = f"{prefix}entry/src/main/ets/device-link/DeviceLinkTypes.ets"
    return [
        ValueCheck("service uuid", base, r"SERVICE_UUID:\s*string\s*=\s*'([^']+)'", CANONICAL["service"]),
        ValueCheck("rx uuid", base, r"RX_CHAR_UUID:\s*string\s*=\s*'([^']+)'", CANONICAL["rx"]),
        ValueCheck("tx uuid", base, r"TX_CHAR_UUID:\s*string\s*=\s*'([^']+)'", CANONICAL["tx"]),
        ValueCheck("proto", base, r"LINK_PROTO_VERSION:\s*number\s*=\s*([0-9]+)", CANONICAL["proto"]),
        ValueCheck("frame max", base, r"MAX_FRAME_BYTES:\s*number\s*=\s*([0-9]+)", CANONICAL["frame_max"]),
        ValueCheck("terminator", base, r"FRAME_TERMINATOR:\s*number\s*=\s*(0x[0-9A-Fa-f]+|[0-9]+)", CANONICAL["terminator"]),
        ValueCheck("partial timeout", base, r"PARTIAL_FRAME_TIMEOUT_MS:\s*number\s*=\s*([0-9]+)", CANONICAL["partial_timeout_ms"]),
        ValueCheck("min mtu", base, r"MIN_MTU:\s*number\s*=\s*([0-9]+)", CANONICAL["min_mtu"]),
        ValueCheck("hello timeout", base, r"HELLO_TIMEOUT_MS:\s*number\s*=\s*([0-9]+)", CANONICAL["hello_timeout_ms"]),
        ValueCheck("ping interval", base, r"PING_INTERVAL_MS:\s*number\s*=\s*([0-9]+)", CANONICAL["ping_interval_ms"]),
        ValueCheck("ping miss limit", base, r"PING_MISS_LIMIT:\s*number\s*=\s*([0-9]+)", CANONICAL["ping_miss_limit"]),
        ValueCheck("max faults", base, r"MAX_FAULTS:\s*number\s*=\s*([0-9]+)", CANONICAL["max_faults"]),
        ValueCheck("headline max", base, r"HEADLINE_MAX_CHARS:\s*number\s*=\s*([0-9]+)", CANONICAL["headline_max"]),
        ValueCheck("line max", base, r"(?:^|[^A-Z_])LINE_MAX_CHARS:\s*number\s*=\s*([0-9]+)", CANONICAL["line_max"]),
        ValueCheck("max lines", base, r"MAX_LINES:\s*number\s*=\s*([0-9]+)", CANONICAL["max_lines"]),
        ValueCheck("ttl min", base, r"TTL_MIN_S:\s*number\s*=\s*([0-9]+)", CANONICAL["ttl_min"]),
        ValueCheck("ttl max", base, r"TTL_MAX_S:\s*number\s*=\s*([0-9]+)", CANONICAL["ttl_max"]),
        ValueCheck("name prefix", base, r"DEVICE_NAME_PREFIX:\s*string\s*=\s*'([^']+)'", CANONICAL["name_prefix"]),
    ]


def error_contains_ets(prefix: str) -> list[ContainsCheck]:
    base = f"{prefix}entry/src/main/ets/device-link/DeviceLinkTypes.ets"
    return [ContainsCheck(f"err code {code}", base, code) for code in ERROR_CODES]


M5_BASE = "src/link/"
M5_CHECKS = [
    ValueCheck("service uuid", M5_BASE + "PassportBle.h", r'kServiceUuid\s*=\s*"([^"]+)"', CANONICAL["service"]),
    ValueCheck("rx uuid", M5_BASE + "PassportBle.h", r'kRxCharUuid\s*=\s*"([^"]+)"', CANONICAL["rx"]),
    ValueCheck("tx uuid", M5_BASE + "PassportBle.h", r'kTxCharUuid\s*=\s*"([^"]+)"', CANONICAL["tx"]),
    ValueCheck("frame max", M5_BASE + "LinkFramer.h", r"kMaxFrameBytes\s*=\s*([0-9]+)", CANONICAL["frame_max"]),
    ValueCheck("terminator", M5_BASE + "LinkFramer.h", r"kFrameTerminator\s*=\s*(0x[0-9A-Fa-f]+|[0-9]+)", CANONICAL["terminator"]),
    ValueCheck("partial timeout", M5_BASE + "LinkFramer.h", r"kPartialFrameTimeoutMs\s*=\s*([0-9]+)", CANONICAL["partial_timeout_ms"]),
    ValueCheck("proto", M5_BASE + "LinkSession.h", r"kProtoVersion\s*=\s*([0-9]+)", CANONICAL["proto"]),
    ValueCheck("min mtu", M5_BASE + "LinkSession.h", r"kMinMtu\s*=\s*([0-9]+)", CANONICAL["min_mtu"]),
    ValueCheck("hello timeout", M5_BASE + "LinkSession.h", r"kHelloTimeoutMs\s*=\s*([0-9]+)", CANONICAL["hello_timeout_ms"]),
    ValueCheck("max faults", M5_BASE + "LinkSession.h", r"kMaxFaults\s*=\s*([0-9]+)", CANONICAL["max_faults"]),
    ValueCheck("headline max", M5_BASE + "LinkSession.h", r"kHeadlineMaxChars\s*=\s*([0-9]+)", CANONICAL["headline_max"]),
    ValueCheck("line max", M5_BASE + "LinkSession.h", r"kLineMaxChars\s*=\s*([0-9]+)", CANONICAL["line_max"]),
    ValueCheck("max lines", M5_BASE + "LinkSession.h", r"kMaxLines\s*=\s*([0-9]+)", CANONICAL["max_lines"]),
    ValueCheck("ttl min", M5_BASE + "LinkSession.h", r"kTtlMinSeconds\s*=\s*([0-9]+)", CANONICAL["ttl_min"]),
    ValueCheck("ttl max", M5_BASE + "LinkSession.h", r"kTtlMaxSeconds\s*=\s*([0-9]+)", CANONICAL["ttl_max"]),
]
M5_CONTAINS = [ContainsCheck(f"err code {code}", M5_BASE + "LinkSession.cpp", code) for code in ERROR_CODES]
M5_CONTAINS.append(ContainsCheck("name prefix", "src/main.cpp", '"Passport-"'))


AI_BASE = "components/device_link/"
AI_CHECKS = [
    ValueCheck("service uuid", AI_BASE + "include/device_link_uuids.h", r'DL_UUID_SERVICE_STR\s+"([^"]+)"', CANONICAL["service"]),
    ValueCheck("rx uuid", AI_BASE + "include/device_link_uuids.h", r'DL_UUID_RX_STR\s+"([^"]+)"', CANONICAL["rx"]),
    ValueCheck("tx uuid", AI_BASE + "include/device_link_uuids.h", r'DL_UUID_TX_STR\s+"([^"]+)"', CANONICAL["tx"]),
    ValueCheck("frame max", AI_BASE + "include/device_link_frame.h", r"DL_FRAME_MAX_BYTES\s+([0-9]+u?)", CANONICAL["frame_max"]),
    ValueCheck("terminator", AI_BASE + "include/device_link_frame.h", r"DL_FRAME_TERMINATOR\s+(0x[0-9A-Fa-f]+u?|[0-9]+u?)", CANONICAL["terminator"]),
    ValueCheck("partial timeout", AI_BASE + "include/device_link_frame.h", r"DL_PARTIAL_TIMEOUT_MS\s+([0-9]+u?)", CANONICAL["partial_timeout_ms"]),
    ValueCheck("proto", AI_BASE + "include/device_link_session.h", r"DL_PROTO_VERSION\s+([0-9]+)", CANONICAL["proto"]),
    ValueCheck("max faults", AI_BASE + "include/device_link_session.h", r"DL_MAX_FAULTS\s+([0-9]+)", CANONICAL["max_faults"]),
    ValueCheck("hello timeout", AI_BASE + "include/device_link_session.h", r"DL_HELLO_TIMEOUT_MS\s+([0-9]+u?)", CANONICAL["hello_timeout_ms"]),
    ValueCheck("ping interval", AI_BASE + "include/device_link_session.h", r"DL_PING_INTERVAL_MS\s+([0-9]+u?)", CANONICAL["ping_interval_ms"]),
    ValueCheck("ping miss limit", AI_BASE + "include/device_link_session.h", r"DL_PING_MISS_LIMIT\s+([0-9]+u?)", CANONICAL["ping_miss_limit"]),
    ValueCheck("headline max", AI_BASE + "include/device_link_session.h", r"DL_HEADLINE_MAX_CHARS\s+([0-9]+)", CANONICAL["headline_max"]),
    ValueCheck("line max", AI_BASE + "include/device_link_session.h", r"DL_LINE_MAX_CHARS\s+([0-9]+)", CANONICAL["line_max"]),
    ValueCheck("max lines", AI_BASE + "include/device_link_session.h", r"DL_MAX_LINES\s+([0-9]+)", CANONICAL["max_lines"]),
    ValueCheck("ttl min", AI_BASE + "include/device_link_session.h", r"DL_TTL_MIN_S\s+([0-9]+)", CANONICAL["ttl_min"]),
    ValueCheck("ttl max", AI_BASE + "include/device_link_session.h", r"DL_TTL_MAX_S\s+([0-9]+)", CANONICAL["ttl_max"]),
]
AI_CONTAINS = [ContainsCheck(f"err code {code}", AI_BASE + "src/device_link_session.c", code) for code in ERROR_CODES]
AI_VECTORS = VectorsCheck("vectors sha256", "tests/vectors/device-link-v1.vectors.json",
                          "docs/device-link-v1.vectors.json")

# Copies the m5 and planetx repositories are expected to ship once they add them.
# See --require-vectors: these two checks are opt-in until the copies land.
M5_VECTORS = VectorsCheck("vectors sha256", "tests/vectors/device-link-v1.vectors.json",
                           "docs/device-link-v1.vectors.json")
PLANETX_VECTORS = VectorsCheck("vectors sha256", "docs/device-link-v1.vectors.json",
                                "docs/device-link-v1.vectors.json")


def normalize(value: str) -> object:
    text = value.strip().strip("\"'")
    if text.lower().startswith("0x"):
        return int(text.rstrip("uU"), 16)
    try:
        return int(text.rstrip("uU"))
    except ValueError:
        return text


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(65536), b""):
            digest.update(chunk)
    return digest.hexdigest()


def run_value(repo: Path, check: ValueCheck) -> tuple[bool, str]:
    path = repo / check.rel_path
    if not path.is_file():
        return False, f"missing file {check.rel_path}"
    text = path.read_text(encoding="utf-8", errors="replace")
    match = re.search(check.pattern, text)
    if match is None:
        return False, f"pattern not found in {check.rel_path}"
    actual = normalize(match.group(1))
    expected = normalize(str(check.expected))
    if actual != expected:
        return False, f"{actual!r} != {expected!r} ({check.rel_path})"
    return True, f"{actual!r}"


def run_contains(repo: Path, check: ContainsCheck) -> tuple[bool, str]:
    path = repo / check.rel_path
    if not path.is_file():
        return False, f"missing file {check.rel_path}"
    text = path.read_text(encoding="utf-8", errors="replace")
    if check.needle not in text:
        return False, f"{check.needle} missing from {check.rel_path}"
    return True, "present"


def run_vectors(repo: Path, check: VectorsCheck) -> tuple[bool, str]:
    path = repo / check.rel_path
    canonical = REPO_ROOT / check.canonical_rel_path
    if not path.is_file():
        return False, f"missing file {check.rel_path}"
    if not canonical.is_file():
        return False, f"missing canonical {check.canonical_rel_path}"
    actual = sha256(path)
    expected = sha256(canonical)
    if actual != expected:
        return False, f"{actual[:12]} != {expected[:12]}"
    return True, actual[:12]


def main() -> int:
    parser = argparse.ArgumentParser(description="device-link-v1 cross-repo constant check")
    parser.add_argument("--repo", action="append", default=[], metavar="NAME=PATH",
                        help="repository root; repeatable (imartos, ai-passport, m5, planetx)")
    parser.add_argument("--require-all", action="store_true",
                        help="fail when a repository is not provided or not found")
    parser.add_argument("--require-vectors", action="store_true",
                        help="also require the m5 and planetx copies of the authoritative "
                             "vectors file to be present and byte-identical. Off by default: "
                             "those two repositories do not ship the copy yet, and turning it "
                             "on would red every pull request until they do. Turn it on in "
                             "the same change that lands the copies.")
    args = parser.parse_args()

    defaults = {
        "imartos": REPO_ROOT,
        "ai-passport": REPO_ROOT.parent / "esp/projects/ai-passport-pilot",
        "m5": REPO_ROOT.parent / "esp/projects/m5stack-cores3-lite",
        "planetx": Path("C:/ServBay/www/PlanetX-harmony"),
    }
    for item in args.repo:
        name, _, raw = item.partition("=")
        defaults[name.strip()] = Path(raw.strip())

    suites = {
        "imartos": (value_checks_ets("") + [], error_contains_ets(""), None),
        "planetx": (value_checks_ets(""), error_contains_ets(""), None),
        "m5": (M5_CHECKS, M5_CONTAINS, None),
        "ai-passport": (AI_CHECKS, AI_CONTAINS, AI_VECTORS),
    }

    # Optional stricter mode: require the vectors copy in the two repositories that
    # do not ship one yet. Disabled by default so the gate stays green while those
    # copies are still missing; enable it in the same change that lands them.
    if args.require_vectors:
        suites["planetx"] = (suites["planetx"][0], suites["planetx"][1], PLANETX_VECTORS)
        suites["m5"] = (suites["m5"][0], suites["m5"][1], M5_VECTORS)

    total = 0
    failures = 0
    skipped: list[str] = []

    for name in ["imartos", "ai-passport", "m5", "planetx"]:
        root = defaults.get(name)
        if root is None or not root.is_dir():
            skipped.append(name)
            print(f"SKIP {name}: {root}")
            continue
        values, contains, vectors = suites[name]
        print(f"\n=== {name}: {root} ===")
        for check in values:
            total += 1
            ok, detail = run_value(root, check)
            print(f"{'PASS' if ok else 'FAIL'} {check.label}: {detail}")
            failures += 0 if ok else 1
        for check in contains:
            total += 1
            ok, detail = run_contains(root, check)
            print(f"{'PASS' if ok else 'FAIL'} {check.label}: {detail}")
            failures += 0 if ok else 1
        if vectors is not None:
            total += 1
            ok, detail = run_vectors(root, vectors)
            print(f"{'PASS' if ok else 'FAIL'} {vectors.label}: {detail}")
            failures += 0 if ok else 1

    print(f"\n{total} checks, {failures} failed, {len(skipped)} repositories skipped")
    if args.require_all and skipped:
        print(f"required repositories missing: {', '.join(skipped)}")
        return 1
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
