#!/usr/bin/env bash
# Runs the headless test suite. Fails on any test failure OR any engine/script error in the log.
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
LOG="$(mktemp)"
"$GODOT" --headless --path . -s res://tests/run_tests.gd -- "$@" 2>&1 | tee "$LOG"
STATUS=${PIPESTATUS[0]}
if grep -E "SCRIPT ERROR|Parse Error|ERROR:|Assertion failed" "$LOG" >/dev/null; then
	echo "Engine reported errors (see above) -> failing." >&2
	STATUS=1
fi
rm -f "$LOG"
exit "$STATUS"
