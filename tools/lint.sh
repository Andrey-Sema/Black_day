#!/usr/bin/env bash
# Style check (gdtoolkit 4): pip install "gdtoolkit==4.*"
set -euo pipefail
cd "$(dirname "$0")/.."
gdformat --check --line-length 100 src tests tools
gdlint src tests tools
