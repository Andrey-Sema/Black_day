#!/usr/bin/env bash
# Runs the headless test suite. Fails on any test failure OR any engine/script error in the log.
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
LOG="$(mktemp)"
# Tests write saves, profiles, options and achievements to user://. Give them a throwaway
# user directory (Linux keeps user:// under XDG_DATA_HOME) so a developer's real data is safe.
USER_DATA="$(mktemp -d)"
XDG_DATA_HOME="$USER_DATA" "$GODOT" --headless --path . -s res://tests/run_tests.gd -- "$@" 2>&1 | tee "$LOG"
STATUS=${PIPESTATUS[0]}
rm -rf "$USER_DATA"
# Tests may provoke an error on purpose by tagging its text with TestCase.EXPECTED_ERROR.
if grep -E "SCRIPT ERROR|Parse Error|ERROR:|Assertion failed" "$LOG" | grep -v "EXPECTED_IN_TEST" >/dev/null; then
	echo "Engine reported errors (see above) -> failing." >&2
	STATUS=1
fi
rm -f "$LOG"
exit "$STATUS"
