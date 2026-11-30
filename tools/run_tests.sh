#!/usr/bin/env bash
# Runs the headless test suite. Fails on any test failure OR any engine/script error in a log.
# Usage: tools/run_tests.sh [--jobs=N] [--record] [--filter=name]
#   --jobs=N   test processes side by side (default: one per core, at most 4; 1 = one process,
#              its log streamed as it runs). Tests are dealt out by their measured length
#              (tests/durations.json), so the processes end at about the same time.
#   --record   rewrite tests/durations.json from this run (run the whole suite for it).
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
JOBS="$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 1)"
JOBS=$((JOBS > 4 ? 4 : JOBS))
RECORD=0
ARGS=()
for arg in "$@"; do
	case "$arg" in
		--jobs=*) JOBS="${arg#--jobs=}" ;;
		--record) RECORD=1 ;;
		*) ARGS+=("$arg") ;;
	esac
done
JOBS=$((JOBS < 1 ? 1 : JOBS))
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
# Tests write saves, profiles, options and achievements to user://. Each process gets a
# throwaway user directory (Linux keeps user:// under XDG_DATA_HOME): a developer's real data
# is safe and the processes do not write over each other's files.
WORK="$(mktemp -d)"
run_shard() {
	local k="$1"
	mkdir -p "$WORK/user$k"
	XDG_DATA_HOME="$WORK/user$k" "$GODOT" --headless --path . -s res://tests/run_tests.gd -- \
		--shard="$k/$JOBS" --durations="$WORK/durations$k.json" ${ARGS[@]+"${ARGS[@]}"}
}
STATUS=0
if [ "$JOBS" -eq 1 ]; then
	run_shard 0 2>&1 | tee "$WORK/log0"
	STATUS=${PIPESTATUS[0]}
else
	echo "Running the tests in $JOBS processes..."
	for ((k = 0; k < JOBS; k++)); do
		(run_shard "$k" >"$WORK/log$k" 2>&1; echo $? >"$WORK/status$k") &
	done
	wait
	PASSED=0
	FAILED=0
	for ((k = 0; k < JOBS; k++)); do
		grep -v "^[0-9]* passed, [0-9]* failed in" "$WORK/log$k"
		[ "$(cat "$WORK/status$k")" = "0" ] || STATUS=1
		read -r p f < <(grep -o "^[0-9]* passed, [0-9]* failed" "$WORK/log$k" | tr -dc '0-9 \n' | awk '{print $1, $2}')
		PASSED=$((PASSED + ${p:-0}))
		FAILED=$((FAILED + ${f:-0}))
	done
	echo
	echo "$PASSED passed, $FAILED failed ($JOBS processes)"
fi
# Tests may provoke an error on purpose by tagging its text with TestCase.EXPECTED_ERROR.
if cat "$WORK"/log* | grep -E "SCRIPT ERROR|Parse Error|ERROR:|Assertion failed" | grep -v "EXPECTED_IN_TEST" >/dev/null; then
	echo "Engine reported errors (see above) -> failing." >&2
	STATUS=1
fi
if [ "$RECORD" -eq 1 ]; then
	python3 - "$WORK" <<'PY'
import glob, json, sys
merged = {}
for path in sorted(glob.glob(sys.argv[1] + "/durations*.json")):
    merged.update(json.load(open(path)))
json.dump(dict(sorted(merged.items())), open("tests/durations.json", "w"), indent="\t")
open("tests/durations.json", "a").write("\n")
print("tests/durations.json: %d tests" % len(merged))
PY
fi
rm -rf "$WORK"
exit "$STATUS"
