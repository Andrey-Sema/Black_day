#!/usr/bin/env bash
# Style check: python -m pip install -r tools/requirements-lint.txt
# gdformat --check and gdlint over src, tests and tools, one process per core; files that
# passed and did not change since are skipped (tools/lint.py; --no-cache checks them all).
set -euo pipefail
cd "$(dirname "$0")/.."
# The Python that has gdtoolkit (python and python3 can be different installations).
for candidate in python3 python py; do
	if command -v "$candidate" >/dev/null 2>&1 && "$candidate" -c "import gdtoolkit" 2>/dev/null; then
		exec "$candidate" tools/lint.py "$@"
	fi
done
echo "gdtoolkit not found: python -m pip install -r tools/requirements-lint.txt" >&2
exit 1
