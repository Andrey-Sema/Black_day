#!/usr/bin/env bash
# Prints the battle checksums of the reference scenarios (criteria P1 and P2,
# docs/CPP_MODULES.md): the same lines on every platform, with or without the library, mean
# the same battles. CI compares the Linux and Windows output.
# --owner: battles of the C++ owner instead, each with a stream of random orders.
# Usage: tools/native_checksums.sh [--no-native | --owner] > checksums.txt   (GODOT=... to pick the binary)
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
if [ "${1:-}" = "--owner" ]; then
	"$GODOT" --headless --path . -s res://tools/order_monkey.gd -- --from=0 --to=12 --ticks=1500 2>&1 |
		tr -d '\r' | grep "^seed"
	exit
fi
for scenario in "--units=100" "--units=300" "--units=150 --siege" "--units=200 --defend"; do
	# shellcheck disable=SC2086
	line="$("$GODOT" --headless --path . -s res://tools/profile_sim.gd -- $scenario "$@" 2>&1 |
		grep -o '^[a-z]* | units [0-9]* | ticks [0-9]*\|checksum -\?[0-9]*' | tr '\n' ' ')"
	echo "$scenario: $line"
done
