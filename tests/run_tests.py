#!/usr/bin/env python3
"""Canonical ProjectHoomans test runner delegating to psychopatzCore/tools/test_kernel."""

from __future__ import annotations

import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CORE = Path(
    os.environ.get("PZ_TEST_CORE_REPOSITORY", ROOT.parent / "psychopatzCore")
).expanduser().resolve()

if str(CORE) not in sys.path:
    sys.path.insert(0, str(CORE))

from tools.test_kernel.py.unified_runner import run_repo_tests


if __name__ == "__main__":
    raise SystemExit(run_repo_tests(ROOT, sys.argv[1:]))
