#!/usr/bin/env bash
# Run only on Linux with isolated profile; this stage is a QA prototype, not a game entry.
set -euo pipefail
cd "$(dirname "$0")/../../.."
[[ $(uname -s) == Linux ]]
ENGINE="${GODOT:-godot}"
WORK=$(mktemp -d /tmp/igor-funded-crash.XXXXXX)
mkdir -p "$WORK"/{home,config,cache}
LOGS="$WORK/logs"
mkdir -p "$LOGS"
CHILD=
cleanup() {
  if [[ -n "$CHILD" ]]; then kill -KILL "$CHILD" 2>/dev/null || :; wait "$CHILD" 2>/dev/null || :; fi
  rm -rf -- "$WORK"
}
trap cleanup EXIT
export HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/config" XDG_CACHE_HOME="$WORK/cache"
engine() {
  exec "$ENGINE" --headless --path "$PWD" res://tools/qa/strategic_campaign/crash_probe.tscn -- "$@"
}
check_log() {
  if grep -Eq 'SCRIPT ERROR|Parse Error|ERROR:|Assertion failed|STRATEGIC_CAMPAIGN_REFUSAL' "$1"; then cat "$1" >&2; exit 1; fi
}
run() {
  local log="$LOGS/$ROLE-$1.log" mode="$2"
  shift 2
  if ! timeout --kill-after=5s 150s "$ENGINE" --headless --path "$PWD" res://tools/qa/strategic_campaign/crash_probe.tscn -- "$ROLE" "$mode" "$@" > "$log" 2>&1; then cat "$log" >&2; exit 1; fi
  check_log "$log"
}
cut() {
  local mode="$1" marker="$2" log="$LOGS/$ROLE-$1.log" status=0
  (engine "$ROLE" "$mode") > "$log" 2>&1 &
  CHILD=$!
  for _ in $(seq 1 1800); do
    if grep -q "^FUNDED_CRASH_READY $marker pid=$CHILD " "$log"; then break; fi
    kill -0 "$CHILD" 2>/dev/null || { cat "$log" >&2; exit 1; }
    sleep 0.1
  done
  grep "^FUNDED_CRASH_READY $marker pid=$CHILD " "$log"
  kill -KILL "$CHILD"
  wait "$CHILD" 2>/dev/null || status=$?
  CHILD=
  [[ $status == 137 ]]
  check_log "$log"
}
if [[ $# == 0 ]]; then set -- defense assault; fi
for ROLE in "$@"; do
  [[ $ROLE == defense || $ROLE == assault ]]
  export XDG_DATA_HOME="$WORK/$ROLE"
  mkdir -p "$XDG_DATA_HOME"
  run prepare prepare
  SLOT="$XDG_DATA_HOME/godot/app_userdata/Black Day/story-campaign/qa_strategic_estate/campaign.json"
  test -s "$SLOT"
  cp "$SLOT" "$WORK/$ROLE-t24"
  run baseline inspect
  cut kill_after_resume after_resume
  cmp "$SLOT" "$WORK/$ROLE-t24"
  run after_resume inspect
  diff -u <(grep '^FUNDED_RECOVERED ' "$LOGS/$ROLE-baseline.log") <(grep '^FUNDED_RECOVERED ' "$LOGS/$ROLE-after_resume.log")
  cut kill_after_stage after_stage
  cmp "$SLOT" "$WORK/$ROLE-t24"
  ORPHAN=$(sed -nE 's/^FUNDED_CRASH_READY after_stage pid=[0-9]+ generation=([a-f0-9]{32}) tick=33$/\1/p' "$LOGS/$ROLE-kill_after_stage.log")
  test -n "$ORPHAN"
  run after_stage inspect "$ORPHAN"
  diff -u <(grep '^FUNDED_RECOVERED ' "$LOGS/$ROLE-baseline.log") <(grep '^FUNDED_RECOVERED ' "$LOGS/$ROLE-after_stage.log")
  run reject reject_candidate "$ORPHAN"
  grep '^FUNDED_REJECTED ' "$LOGS/$ROLE-reject.log"
  cmp "$SLOT" "$WORK/$ROLE-t24"
  run advance advance "$ORPHAN"
  grep '^FUNDED_ADVANCED ' "$LOGS/$ROLE-advance.log" >/dev/null
  if cmp -s "$SLOT" "$WORK/$ROLE-t24"; then echo "no new pointer" >&2; exit 1; fi
  cp "$SLOT" "$WORK/$ROLE-t40"
  cut kill_before_result_commit before_result
  cmp "$SLOT" "$WORK/$ROLE-t40"
  run finish finish
  diff -u <(grep '^FUNDED_TERMINAL_RECEIPT ' "$LOGS/$ROLE-kill_before_result_commit.log") <(grep '^FUNDED_TERMINAL_RECEIPT ' "$LOGS/$ROLE-finish.log")
  grep '^FUNDED_SETTLED ' "$LOGS/$ROLE-finish.log" >/dev/null
  if [[ $ROLE == assault ]]; then run followup followup; fi
  run audit audit
  grep '^STRATEGIC_CAMPAIGN_AUDIT ' "$LOGS/$ROLE-audit.log" >/dev/null
  echo "FUNDED_CRASH_RECOVERY $ROLE: 3 SIGKILL cuts, exact signed receipt, orphan rejected, no duplicate escrow"
done
