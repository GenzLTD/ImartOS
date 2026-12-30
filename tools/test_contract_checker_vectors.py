#!/usr/bin/env python3
"""Regression tests for the --require-vectors switch of the contract checker.

The switch must stay opt-in: the m5 and planetx repositories do not ship the
vectors copy yet, so turning it on by default would red every pull request.
These tests pin that behaviour and prove the stricter mode really does fail
when the copies are missing.
"""
from __future__ import annotations

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

CHECKER = Path(__file__).resolve().parent / "check_device_link_contract.py"
REPO_ROOT = CHECKER.parent.parent

# --- 备份盘盘符会漂移（2026-12-31 实测）----------------------------------------
# 同一块 232 GB 的 exFAT USB 备份盘，Windows 先分配 D:、重插后又分配 E:。
# 这里固定写死 D:/GenzLTDbackup 的结果是：换到 E: 布局时 copytree 直接
# FileNotFoundError，整个回归测试跑不起来。改为「候选列表里取第一个真实存在的」。
BACKUP_CANDIDATES = [
    Path(r"D:/servbay-win-kit/GenzLTDbackup"),
    Path(r"D:/GenzLTDbackup"),
    Path(r"E:/servbay-win-kit/GenzLTDbackup"),
    Path(r"E:/GenzLTDbackup"),
]


def _first_existing(candidates):
    for c in candidates:
        if c.is_dir():
            return c
    return candidates[0]


BACKUP = _first_existing(BACKUP_CANDIDATES)
AI = BACKUP / "ai-passport-pilot"
M5 = BACKUP / "m5stack-cores3-lite"
PLANETX = BACKUP / "PlanetX-harmony"


def run(*extra: str) -> tuple[int, str]:
    cmd = [sys.executable, str(CHECKER), "--require-all",
           "--repo", f"imartos={REPO_ROOT}",
           "--repo", f"ai-passport={AI}",
           "--repo", f"m5={M5}",
           "--repo", f"planetx={PLANETX}",
           *extra]
    proc = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
    return proc.returncode, proc.stdout + proc.stderr


def test_default_mode_is_green() -> None:
    code, out = run()
    assert "97 checks, 0 failed, 0 repositories skipped" in out, out[-500:]
    assert code == 0, out[-500:]
    print("PASS default mode: 97 checks, 0 failed")


def test_require_vectors_flags_missing_copies() -> None:
    code, out = run("--require-vectors")
    assert "99 checks, 2 failed" in out, out[-500:]
    assert "FAIL vectors sha256" in out, out[-500:]
    assert code == 1, out[-500:]
    print("PASS --require-vectors: 99 checks, 2 failed (m5 + planetx copies missing)")


def test_require_vectors_passes_when_copies_are_byte_identical() -> None:
    """Copy the canonical vectors into a scratch clone and prove the check goes green."""
    canonical = REPO_ROOT / "docs/device-link-v1.vectors.json"
    assert canonical.is_file(), canonical

    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        m5 = root / "m5"
        planetx = root / "planetx"
        shutil.copytree(M5, m5)
        shutil.copytree(PLANETX, planetx)
        # Drop the .git dir so copytree artifacts do not confuse the checker.
        shutil.rmtree(m5 / ".git", ignore_errors=True)
        shutil.rmtree(planetx / ".git", ignore_errors=True)

        (m5 / "tests/vectors").mkdir(parents=True, exist_ok=True)
        shutil.copy(canonical, m5 / "tests/vectors/device-link-v1.vectors.json")
        shutil.copy(canonical, planetx / "docs/device-link-v1.vectors.json")

        cmd = [sys.executable, str(CHECKER), "--require-all", "--require-vectors",
               "--repo", f"imartos={REPO_ROOT}",
               "--repo", f"ai-passport={AI}",
               "--repo", f"m5={m5}",
               "--repo", f"planetx={planetx}"]
        proc = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
        out = proc.stdout + proc.stderr
        assert "99 checks, 0 failed" in out, out[-800:]
        assert proc.returncode == 0, out[-800:]
    print("PASS --require-vectors: 99 checks, 0 failed once copies are byte-identical")


def main() -> int:
    tests = [
        test_default_mode_is_green,
        test_require_vectors_flags_missing_copies,
        test_require_vectors_passes_when_copies_are_byte_identical,
    ]
    failed = 0
    for test in tests:
        try:
            test()
        except AssertionError as exc:
            failed += 1
            print(f"FAIL {test.__name__}: {exc}")
    print(f"\n{len(tests) - failed}/{len(tests)} tests passed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
