#!/usr/bin/env bash
# Run a synthetic story slice in independent Godot processes and compare outcomes.
set -euo pipefail
cd "$(dirname "$0")/../.."
if [ "$(uname -s)" != Linux ]; then
	echo "This probe only runs on Linux, where its XDG paths isolate saves." >&2
	exit 2
fi

GODOT="${GODOT:-godot}"
WORK="$(mktemp -d)"
trap 'rm -rf -- "$WORK"' EXIT
export XDG_CONFIG_HOME="$WORK/config" XDG_CACHE_HOME="$WORK/cache"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$WORK/continuous" "$WORK/restarted"

run() {
	local mode="$1" layout="$2" log="$WORK/$1.log"
	if ! XDG_DATA_HOME="$WORK/$layout" timeout --kill-after=5s 120s "$GODOT" --headless --path . \
		res://tools/qa/story_expansion/demo.tscn -- "$mode" >"$log" 2>&1; then
		cat "$log" >&2
		exit 1
	fi
	if grep -Eq 'SCRIPT ERROR|Parse Error|ERROR:|Assertion failed' "$log"; then
		cat "$log" >&2
		exit 1
	fi
}

# The imported project is required, just as for the repository's other headless probes.
run continuous continuous
run prepare restarted
run resume restarted
run audit restarted

grep '^STORY_EXPANSION_PREPARED ' "$WORK/prepare.log"
grep -E '^STORY_EXPANSION_CHECKPOINT_PROOF defense-v[0-9]+:' "$WORK/prepare.log" >"$WORK/prepared.proof"
grep -E '^STORY_EXPANSION_CHECKPOINT_PROOF defense-v[0-9]+:' "$WORK/resume.log" >"$WORK/resumed.proof"
test "$(wc -l <"$WORK/prepared.proof")" -eq 1
test "$(wc -l <"$WORK/resumed.proof")" -eq 1
diff -u "$WORK/prepared.proof" "$WORK/resumed.proof"
cat "$WORK/resumed.proof"
grep '^STORY_EXPANSION_RESULT ' "$WORK/continuous.log" >"$WORK/continuous.result"
grep '^STORY_EXPANSION_RESULT ' "$WORK/resume.log" >"$WORK/resume.result"
test "$(wc -l <"$WORK/continuous.result")" -eq 1
test "$(wc -l <"$WORK/resume.result")" -eq 1
diff -u "$WORK/continuous.result" "$WORK/resume.result"
cat "$WORK/resume.result"
grep "^STORY_EXPANSION_AUDIT:" "$WORK/audit.log"
grep '^FUNDED_STORY_EXPANSION_AUDIT:' "$WORK/audit.log"
echo 'STORY_EXPANSION_RESTART_MATCH: continuous and fresh-process resume, exact funded ledger and roster'
