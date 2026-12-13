#!/usr/bin/env bash
# Style check: python -m pip install -r tools/requirements-lint.txt
set -euo pipefail
cd "$(dirname "$0")/.."
# On a formatting failure, print the change gdformat wants (CI logs then show the fix).
if ! gdformat --check --line-length 100 src tests tools; then
	gdformat --diff --line-length 100 src tests tools || true
	exit 1
fi
gdlint src tests tools
