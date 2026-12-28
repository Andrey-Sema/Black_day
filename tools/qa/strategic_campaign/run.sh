#!/usr/bin/env bash
# Real native scope, exact signed v4 restart and crash-before-commit proof on Linux.
set -euo pipefail
cd "$(dirname "$0")/../../.."
if [ "$(uname -s)" != Linux ]; then
	echo "This probe only runs on Linux, where XDG paths isolate saves." >&2
	exit 2
fi
GODOT="${GODOT:-godot}"
WORK="$(mktemp -d)"
crash_pid=
cleanup() {
	if [ -n "$crash_pid" ]; then
		kill -KILL "$crash_pid" 2>/dev/null || :
		wait "$crash_pid" 2>/dev/null || :
	fi
	rm -rf -- "$WORK"
}
trap cleanup EXIT
export XDG_CONFIG_HOME="$WORK/config" XDG_CACHE_HOME="$WORK/cache"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME"
probe=res://tools/qa/strategic_campaign/probe.tscn
run() {
	local role="$1" mode="$2" scope="$3" log="$WORK/$1-$2.log"
	shift 3
	if ! XDG_DATA_HOME="$WORK/$role-$scope" timeout --kill-after=5s 150s "$GODOT" --headless \
		--path . "$probe" -- "$role" "$mode" "$@" >"$log" 2>&1; then
		cat "$log" >&2
		exit 1
	fi
	if grep -Eq 'SCRIPT ERROR|Parse Error|ERROR:|Assertion failed|STRATEGIC_CAMPAIGN_REFUSAL' "$log"; then
		cat "$log" >&2
		exit 1
	fi
}
crash() {
	local role="$1" mode="$2" marker="$3" log="$WORK/$1-$2.log" code saved
	saved="$(find "$WORK/$role-restart" -type f -path '*/story-campaign/qa_strategic_estate/campaign.json')"
	test -f "$saved"
	cp -- "$saved" "$WORK/$role-durable.json"
	XDG_DATA_HOME="$WORK/$role-restart" "$GODOT" --headless \
		--path . "$probe" -- "$role" "$mode" >"$log" 2>&1 &
	crash_pid=$!
	for _ in $(seq 1 1500); do
		if grep -q "^$marker " "$log"; then
			break
		fi
		if ! kill -0 "$crash_pid" 2>/dev/null; then
			cat "$log" >&2
			exit 1
		fi
		sleep 0.1
	done
	grep "^$marker " "$log"
	kill -KILL "$crash_pid"
	code=0
	wait "$crash_pid" 2>/dev/null || code=$?
	crash_pid=
	test "$code" -eq 137
	cmp -- "$WORK/$role-durable.json" "$saved"
}
if [ "$#" -eq 0 ]; then
	set -- defense assault
fi
for role in "$@"; do
	test "$role" = assault || test "$role" = defense
	run "$role" continuous continuous
	run "$role" pending restart
	crash "$role" launch_crash STRATEGIC_CAMPAIGN_LAUNCH_CRASH_READY
	orphan="$(sed -n 's/^STRATEGIC_CAMPAIGN_LAUNCH_CRASH_READY //p' "$WORK/$role-launch_crash.log")"
	run "$role" resume_launch restart "$orphan"
	crash "$role" crash STRATEGIC_CAMPAIGN_CRASH_READY
	run "$role" resolve restart
	if [ "$role" = assault ]; then
		run "$role" followup restart
		diff -u <(grep '^STRATEGIC_CAMPAIGN_LAST ' "$WORK/$role-continuous.log") \
			<(grep '^STRATEGIC_CAMPAIGN_LAST ' "$WORK/$role-followup.log")
		cat "$WORK/$role-followup.log"
	fi
	diff -u <(grep '^STRATEGIC_CAMPAIGN_FIRST ' "$WORK/$role-continuous.log") \
		<(grep '^STRATEGIC_CAMPAIGN_FIRST ' "$WORK/$role-resolve.log")
	run "$role" audit restart
	cat "$WORK/$role-resolve.log" "$WORK/$role-audit.log"
	echo "STRATEGIC_CAMPAIGN_RESTART_MATCH: $role two real SIGKILL cuts, unchanged prior map, no duplicate escrow or settlement"
done
