#!/usr/bin/env bash
# Style check: python -m pip install -r tools/requirements-lint.txt
# gdformat --check and gdlint over src, tests and tools, one process per core; files that
# passed and did not change since are skipped (tools/lint.py; --no-cache checks them all).
set -euo pipefail
cd "$(dirname "$0")/.."
PYTHON="$(command -v python3 || command -v python)"
exec "$PYTHON" tools/lint.py "$@"
