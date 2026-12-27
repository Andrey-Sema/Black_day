#!/usr/bin/env bash
# Runs the headless test suite. Fails on any test failure OR any engine/script error in a log.
# Usage: tools/run_tests.sh [--jobs=N] [--part=K/N] [--record] [--filter=name] [--quick]
#   --jobs=N   test processes side by side (default: one per core, at most 8; 1 = one process,
#              its log streamed as it runs). Tests are dealt out by their measured length
#              (tests/durations.json), so the processes end at about the same time.
#   --part=K/N only the K-th of N shares of the suite (0-based; CI runs the shares on separate
#              machines). Shares are dealt by measured length.
#   --record   write this run's lengths to tests/durations.json (the whole suite rewrites
#              it; a run with --filter or --quick updates its own tests only).
#   --quick    skip the long simulations (5 s or more): minutes instead of most of an hour, for work
#              in progress. Before a merge, run the whole suite.
#   --filter=  only test files whose path contains this text, e.g. --filter=sim/test_siege
#              (several: --filter=sim/test_siege,unit/test_edges)
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
JOBS="$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 1)"
JOBS=$((JOBS > 8 ? 8 : JOBS))
PART="0/1"
RECORD=0
PARTIAL=0
ARGS=()
for arg in "$@"; do
	case "$arg" in
		--jobs=*) JOBS="${arg#--jobs=}" ;;
		--record) RECORD=1 ;;
		--part=*) PART="${arg#--part=}"; PARTIAL=1 ;;
		--filter=* | --quick) PARTIAL=1; ARGS+=("$arg") ;;
		*) ARGS+=("$arg") ;;
	esac
done
JOBS=$((JOBS < 1 ? 1 : JOBS))
# Import new or changed files (and new class_name scripts); skipped when nothing changed since
# the last import of a test run.
STAMP=.godot/run_tests_import.stamp
if [ ! -f "$STAMP" ] || [ -n "$(find src tests tools scenes assets data bin project.godot \
	-newer "$STAMP" -print -quit 2>/dev/null)" ]; then
	"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
	mkdir -p .godot && touch "$STAMP"
fi
# Tests write saves, profiles, options and achievements to user://. Each process gets a
# throwaway user directory (Linux keeps user:// under XDG_DATA_HOME, Windows under APPDATA):
# a developer's real data is safe and the processes do not write over each other's files.
WORK="$(mktemp -d)"
user_dir() {
	# Git Bash / MSYS: Godot reads APPDATA, and needs it as a Windows path.
	if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else echo "$1"; fi
}
godot_path() {
	# A path on Godot's command line: C:/... under Git Bash / MSYS.
	if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi
}
# Share K of N on this machine, one process per share of it: process k runs share K*JOBS+k of
# N*JOBS.
PART_INDEX="${PART%/*}"
PARTS="${PART#*/}"
run_shard() {
	local k="$1"
	mkdir -p "$WORK/user$k"
	XDG_DATA_HOME="$WORK/user$k" APPDATA="$(user_dir "$WORK/user$k")" \
		"$GODOT" --headless --path . -s res://tests/run_tests.gd -- \
		--shard="$((PART_INDEX * JOBS + k))/$((PARTS * JOBS))" \
		--durations="$(godot_path "$WORK/durations$k.json")" ${ARGS[@]+"${ARGS[@]}"}
}
STATUS=0
PASSED=0
FAILED=0
# Each launched child must report one terminal test summary. A filtered run may
# legitimately deal no tests to a child (0/0), but silence is not a test result.
# Keep the raw exit code even for a launch failure before Godot prints its banner.
report_shard() {
	local k="$1" exit_status="$2" log="$WORK/log$1"
	local global="$((PART_INDEX * JOBS + k))/$((PARTS * JOBS))"
	local count=0 p=0 f=0 summary=""
	if [ -s "$log" ]; then
		count="$(grep -cE '^[0-9]+ passed, [0-9]+ failed in ' "$log")"
		if [ "$count" -eq 1 ]; then
			summary="$(grep -E '^[0-9]+ passed, [0-9]+ failed in ' "$log")"
			read -r p _ f _ <<<"$summary"
		else
			echo "Shard $global (process $k): expected one terminal summary, found $count." >&2
			STATUS=1
		fi
	else
		echo "Shard $global (process $k): missing or empty child log." >&2
		STATUS=1
	fi
	if [ "$exit_status" != "0" ] || [ "$f" -ne 0 ]; then
		[ "$STATUS" -ne 0 ] || STATUS=1
	fi
	PASSED=$((PASSED + p))
	FAILED=$((FAILED + f))
	echo "Shard $global (process $k): exit=$exit_status, summaries=$count, passed=$p, failed=$f"
}
if [ "$JOBS" -eq 1 ]; then
	run_shard 0 2>&1 | tee "$WORK/log0"
	child_status=${PIPESTATUS[0]}
	STATUS=$child_status
	report_shard 0 "$child_status"
else
	echo "Running the tests in $JOBS processes..."
	for ((k = 0; k < JOBS; k++)); do
		(run_shard "$k" >"$WORK/log$k" 2>&1; echo $? >"$WORK/status$k") &
	done
	wait
	for ((k = 0; k < JOBS; k++)); do
		if [ -f "$WORK/log$k" ]; then
			grep -vE '^[0-9]+ passed, [0-9]+ failed in ' "$WORK/log$k"
		fi
		child_status="missing"
		if [ -s "$WORK/status$k" ]; then
			child_status="$(cat "$WORK/status$k")"
		fi
		report_shard "$k" "$child_status"
	done
	echo
	echo "$PASSED passed, $FAILED failed ($JOBS processes)"
fi
# Tests may provoke an error on purpose by tagging its text with TestCase.EXPECTED_ERROR.
if cat "$WORK"/log* | grep -E "SCRIPT ERROR|Parse Error|ERROR:|Assertion failed" | grep -v "EXPECTED_IN_TEST" >/dev/null; then
	echo "Engine reported errors (see above) -> failing." >&2
	STATUS=1
fi
if ! grep -qE "^[1-9][0-9]* passed" "$WORK"/log*; then
	echo "No test ran -> failing." >&2
	STATUS=1
fi
if [ "$RECORD" -eq 1 ]; then
	python3 - "$WORK" "$PARTIAL" <<'PY'
import glob, json, sys
merged = {}
if sys.argv[2] == "1":  # a partial run keeps the lengths of the tests it skipped
    merged = json.load(open("tests/durations.json"))
for path in sorted(glob.glob(sys.argv[1] + "/durations*.json")):
    merged.update(json.load(open(path)))
json.dump(dict(sorted(merged.items())), open("tests/durations.json", "w"), indent="\t")
open("tests/durations.json", "a").write("\n")
print("tests/durations.json: %d tests" % len(merged))
PY
fi
rm -rf "$WORK"
exit "$STATUS"
