#!/usr/bin/env bash
# Interrupt only a child Godot instance. The Linux fixture uses isolated XDG saves.
set -euo pipefail
cd "$(dirname "$0")/../.."
if [ "$(uname -s)" != Linux ]; then
	echo "This process-kill probe only runs on Linux." >&2
	exit 2
fi

GODOT="${GODOT:-godot}"
MODE=()
END=1200
if [ "${1:-}" = --assault ]; then
	MODE=(--assault)
	END=4220
elif [ "$#" -ne 0 ]; then
	echo "Usage: $0 [--assault]" >&2
	exit 2
fi
WORK="$(mktemp -d)"
CHILD=
cleanup() {
	if [ -n "$CHILD" ]; then
		kill -KILL "$CHILD" 2>/dev/null || true
		wait "$CHILD" 2>/dev/null || true
	fi
	rm -rf -- "$WORK"
}
trap cleanup EXIT
export XDG_CONFIG_HOME="$WORK/config" XDG_CACHE_HOME="$WORK/cache" XDG_DATA_HOME="$WORK/data"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME"

engine() {
	exec "$GODOT" --headless --path . res://tools/qa/story_operation_crash/probe.tscn -- "$@" "${MODE[@]}"
}
check_log() {
	if grep -Eq 'SCRIPT ERROR|Parse Error|ERROR:|Assertion failed' "$1"; then
		cat "$1" >&2
		exit 1
	fi
}
run() {
	local log="$WORK/$1.log"
	shift
	(engine "$@") >"$log" 2>&1 || { cat "$log" >&2; exit 1; }
	check_log "$log"
}
stop_at() {
	local mode="$1" stage="$2" log="$WORK/$1.log" i status=0
	(engine "$mode") >"$log" 2>&1 &
	CHILD=$!
	for i in $(seq 1 400); do
		if grep -q "^CRASH_READY $stage pid=$CHILD " "$log"; then break; fi
		kill -0 "$CHILD" 2>/dev/null || { cat "$log" >&2; exit 1; }
		sleep 0.05
	done
	grep -q "^CRASH_READY $stage pid=$CHILD " "$log" || { cat "$log" >&2; exit 1; }
	kill -KILL "$CHILD"
	wait "$CHILD" 2>/dev/null || status=$?
	CHILD=
	test "$status" -eq 137
	check_log "$log"
	grep "^CRASH_READY $stage " "$log"
}

run prepare prepare
SLOT_FILE="$XDG_DATA_HOME/godot/app_userdata/Black Day/story-campaign/qa_immutable_recovery/operation.json"
test -s "$SLOT_FILE"
sha256sum "$SLOT_FILE" >"$WORK/committed-slot"
grep '^PREPARED ' "$WORK/prepare.log" | sed 's/^PREPARED //' >"$WORK/pinned"
stop_at kill_after_resume after_resume
sha256sum -c --status "$WORK/committed-slot"
run resumed inspect
grep '^RECOVERED ' "$WORK/resumed.log" | sed 's/^RECOVERED //' >"$WORK/reopened"
diff -u "$WORK/pinned" "$WORK/reopened"

stop_at kill_after_stage after_stage
sha256sum -c --status "$WORK/committed-slot"
ABANDONED="$(sed -nE 's/^CRASH_READY after_stage pid=[0-9]+ generation=([a-f0-9]{32}) tick=33$/\1/p' "$WORK/kill_after_stage.log")"
test -n "$ABANDONED"
run staged inspect "$ABANDONED"
grep '^RECOVERED ' "$WORK/staged.log" | sed 's/^RECOVERED //' >"$WORK/reopened"
diff -u "$WORK/pinned" "$WORK/reopened"
grep '^RECOVERED ' "$WORK/staged.log"
run reject reject_candidate "$ABANDONED"
grep '^REJECTED authentic receipt from uncommitted generation; durable pointer unchanged$' "$WORK/reject.log"
sha256sum -c --status "$WORK/committed-slot"
run advance advance "$ABANDONED"
grep '^ADVANCED tick=40 ' "$WORK/advance.log"
sha256sum "$SLOT_FILE" >"$WORK/advanced-slot"
if cmp -s "$WORK/committed-slot" "$WORK/advanced-slot"; then
	echo "Strategic pointer was not advanced" >&2
	exit 1
fi

stop_at kill_before_result_commit before_result_commit
sha256sum -c --status "$WORK/advanced-slot"
run finish finish
grep '^TERMINAL_RECEIPT ' "$WORK/kill_before_result_commit.log" >"$WORK/result-before"
grep '^TERMINAL_RECEIPT ' "$WORK/finish.log" >"$WORK/result-after"
diff -u "$WORK/result-before" "$WORK/result-after"
run audit audit
grep "^AUDITED once_only minute=10080 terminal_tick=$END\$" "$WORK/audit.log"
echo 'STORY_OPERATION_CRASH_RECOVERY: three process kills, committed map bytes unchanged, no double settlement'
