#!/usr/bin/env bash
# Stable CI and developer entry point. V2 persistence is retired; keep both
# existing role invocations routed to the funded three-cut recovery proof.
set -euo pipefail
base="$(dirname "$0")"
if [ "$#" -eq 0 ]; then
	exec "$base/strategic_campaign/run_three_cuts.sh" defense
elif [ "$#" -eq 1 ] && [ "$1" = --assault ]; then
	exec "$base/strategic_campaign/run_three_cuts.sh" assault
fi
echo "Usage: $0 [--assault]" >&2
exit 2
