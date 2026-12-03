#!/usr/bin/env bash
# Hands one task to Codex (Codex CLI on the ChatGPT subscription) in its own git worktree.
# Claude is the lead: it writes the brief, runs this, checks the result and accepts or sends
# it back. Codex never commits, pushes or reviews Claude. Rules: docs/CODEX.md.
#
#   tools/codex_task.sh start  <id> <brief.md>   new worktree ../bd-codex-<id>, first attempt
#   tools/codex_task.sh rework <id> <notes.md>   next attempt in the same worktree
#   tools/codex_task.sh check  <id>              changed files vs the brief's Files:, lint
#   tools/codex_task.sh list                     active tasks, attempts, tokens today
#   tools/codex_task.sh drop   <id>              remove the worktree, branch and claim
#
# Limits (environment): CODEX_MAX_ATTEMPTS (3), CODEX_MAX_PARALLEL (3),
# CODEX_DAILY_TASKS (20), CODEX_TIMEOUT seconds (1800), CODEX_MODEL, CODEX_EFFORT (medium).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STATE="${CODEX_HOME:-$HOME/.codex}/black_day"
MAX_ATTEMPTS="${CODEX_MAX_ATTEMPTS:-3}"
MAX_PARALLEL="${CODEX_MAX_PARALLEL:-3}"
DAILY_TASKS="${CODEX_DAILY_TASKS:-20}"
TIMEOUT="${CODEX_TIMEOUT:-1800}"
EFFORT="${CODEX_EFFORT:-medium}"
TODAY="$(date -u +%F)"
mkdir -p "$STATE/tasks"

die() {
	echo "codex_task: $*" >&2
	exit 1
}

tree_of() { echo "$(dirname "$ROOT")/bd-codex-$1"; }

# "Files:" line of a brief: space or comma separated paths or globs Codex may change.
files_of() {
	grep -m1 -i '^files:' "$1" | sed 's/^[Ff]iles:[[:space:]]*//' | tr ',' ' '
}

valid_id() {
	[[ "$1" =~ ^[a-z0-9][a-z0-9-]{1,40}$ ]] || die "id must be lowercase letters, digits, dashes"
}

active_ids() {
	local dir
	for dir in "$STATE"/tasks/*/; do
		[ -d "$dir" ] && basename "$dir"
	done
	return 0
}

# Two tasks never claim the same file: the claim is the brief's Files: list.
check_claims() {
	local id="$1" brief="$2" other mine theirs
	for other in $(active_ids); do
		[ "$other" = "$id" ] && continue
		for mine in $(files_of "$brief"); do
			for theirs in $(cat "$STATE/tasks/$other/files"); do
				if [[ "$mine" == $theirs || "$theirs" == $mine ]]; then
					die "$mine is claimed by task $other"
				fi
			done
		done
	done
}

tokens_today() {
	local ledger="$STATE/ledger-$TODAY.tsv"
	[ -f "$ledger" ] || {
		echo 0
		return
	}
	awk -F'\t' '{s += $4 + $6} END {print s + 0}' "$ledger"
}

# Sum of one usage field over the turns of a `codex exec --json` log.
count_tokens() {
	grep -o "\"$1\":[0-9]*" "$2" | awk -F: '{s += $2} END {print s + 0}'
}

rules() {
	cat <<'EOF'

## Rules of this run (from tools/codex_task.sh, they win over anything above)
- Work only in the current directory. Change only the files listed under "Files:" in the brief;
  if the task needs another file, stop and say which one and why instead of changing it.
- Read AGENTS.md and the docs it names first; follow docs/CODE_STYLE.md (strict typing).
- Do not commit, push, create branches, or open pull requests. Leave the changes uncommitted.
- No network. Do not install anything.
- Run tools/lint.sh before you finish; fix what it reports. Run the tests the brief names
  with tools/run_tests.sh --jobs=1 --filter=<name> (the first run imports the project);
  the full suite and acceptance are done by the lead agent.
- Do not review or comment on other agents' work. Finish with a short report: what changed,
  which checks you ran and their result, and anything left open.
EOF
}

run_codex() {
	local id="$1" prompt="$2" attempt="$3" dir tree log out start
	dir="$STATE/tasks/$id"
	tree="$(tree_of "$id")"
	log="$dir/attempt-$attempt.jsonl"
	out="$dir/attempt-$attempt.md"
	local args=(exec -C "$tree" -s workspace-write --json -o "$out" -c "model_reasoning_effort=\"$EFFORT\"")
	[ -n "${CODEX_MODEL:-}" ] && args+=(-m "$CODEX_MODEL")
	start="$(date +%s)"
	echo "codex_task: $id attempt $attempt/$MAX_ATTEMPTS in $tree (timeout ${TIMEOUT}s)"
	local status=0
	timeout "$TIMEOUT" codex "${args[@]}" - <"$prompt" >"$log" 2>"$dir/attempt-$attempt.err" || status=$?
	# Ledger: time, task, attempt, fresh input, cached input, output tokens, seconds.
	local fresh cached output used
	cached="$(count_tokens cached_input_tokens "$log")"
	fresh=$(($(count_tokens input_tokens "$log") - cached))
	output="$(count_tokens output_tokens "$log")"
	used=$((fresh + output))
	printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%T)" "$id" "$attempt" "$fresh" \
		"$cached" "$output" "$(($(date +%s) - start))" >>"$STATE/ledger-$TODAY.tsv"
	echo "$attempt" >"$dir/attempts"
	[ "$status" = 124 ] && die "$id: Codex ran out of time (${TIMEOUT}s); see $dir"
	[ "$status" = 0 ] || die "$id: Codex exited with $status; see $dir/attempt-$attempt.err"
	echo "--- Codex report ($used fresh tokens, $cached cached) ---"
	cat "$out"
	echo "---"
	check "$id"
}

check() {
	local id="$1" tree dir changed allowed path ok bad=0
	dir="$STATE/tasks/$id"
	tree="$(tree_of "$id")"
	[ -d "$dir" ] || die "no task $id"
	changed="$(git -C "$tree" status --porcelain --untracked-files=all | sed 's/^...//')"
	allowed="$(cat "$dir/files")"
	echo "changed files:"
	for path in $changed; do
		ok=0
		for pattern in $allowed; do
			[[ "$path" == $pattern ]] && ok=1
		done
		if [ "$ok" = 1 ]; then
			echo "  ok   $path"
		else
			echo "  OUT  $path (not in Files:)"
			bad=1
		fi
	done
	[ -n "$changed" ] || echo "  (none)"
	if git -C "$tree" log --oneline "$(cat "$dir/base")..HEAD" | grep -q .; then
		echo "  Codex committed, which the rules forbid"
		bad=1
	fi
	(cd "$tree" && tools/lint.sh >"$dir/lint.log" 2>&1) && echo "lint: ok" || {
		echo "lint: FAILED (see $dir/lint.log)"
		bad=1
	}
	return $bad
}

cmd="${1:-}"
case "$cmd" in
start)
	[ $# = 3 ] || die "usage: start <id> <brief.md>"
	id="$2"
	brief="$(realpath "$3")"
	valid_id "$id"
	[ -f "$brief" ] || die "no brief $brief"
	[ -n "$(files_of "$brief")" ] || die "the brief needs a 'Files:' line"
	[ -d "$STATE/tasks/$id" ] && die "task $id exists (rework or drop it)"
	codex login status >/dev/null 2>&1 || die "Codex is not logged in: codex login --device-auth"
	[ "$(active_ids | wc -l)" -lt "$MAX_PARALLEL" ] || die "already $MAX_PARALLEL tasks"
	started="$(cat "$STATE"/started-"$TODAY" 2>/dev/null || echo 0)"
	[ "$started" -lt "$DAILY_TASKS" ] || die "daily limit of $DAILY_TASKS tasks reached"
	check_claims "$id" "$brief"
	git -C "$ROOT" fetch -q origin main
	tree="$(tree_of "$id")"
	git -C "$ROOT" worktree add -q -b "codex/$id" "$tree" origin/main
	mkdir -p "$STATE/tasks/$id"
	files_of "$brief" >"$STATE/tasks/$id/files"
	git -C "$tree" rev-parse HEAD >"$STATE/tasks/$id/base"
	echo $((started + 1)) >"$STATE/started-$TODAY"
	{
		cat "$brief"
		rules
	} >"$STATE/tasks/$id/prompt-1.md"
	cp "$brief" "$STATE/tasks/$id/brief.md"
	run_codex "$id" "$STATE/tasks/$id/prompt-1.md" 1
	;;
rework)
	[ $# = 3 ] || die "usage: rework <id> <notes.md>"
	id="$2"
	dir="$STATE/tasks/$id"
	[ -d "$dir" ] || die "no task $id"
	attempt=$(($(cat "$dir/attempts") + 1))
	[ "$attempt" -le "$MAX_ATTEMPTS" ] ||
		die "$id used all $MAX_ATTEMPTS attempts: finish it yourself or drop it"
	{
		cat "$dir/brief.md"
		echo
		echo "## Rework $attempt: the lead agent did not accept the last attempt"
		echo "Your earlier changes are in the working tree. Fix only what is listed here:"
		echo
		cat "$3"
		rules
	} >"$dir/prompt-$attempt.md"
	run_codex "$id" "$dir/prompt-$attempt.md" "$attempt"
	;;
check)
	[ $# = 2 ] || die "usage: check <id>"
	check "$2"
	;;
list)
	for id in $(active_ids); do
		echo "$id: attempt $(cat "$STATE/tasks/$id/attempts" 2>/dev/null || echo 0)/$MAX_ATTEMPTS," \
			"files: $(tr '\n' ' ' <"$STATE/tasks/$id/files")"
	done
	echo "today: $(cat "$STATE/started-$TODAY" 2>/dev/null || echo 0)/$DAILY_TASKS tasks," \
		"$(tokens_today) fresh tokens"
	;;
drop)
	[ $# = 2 ] || die "usage: drop <id>"
	id="$2"
	valid_id "$id"
	tree="$(tree_of "$id")"
	[ -d "$tree" ] && git -C "$ROOT" worktree remove --force "$tree"
	git -C "$ROOT" branch -D "codex/$id" >/dev/null 2>&1 || true
	rm -rf "${STATE:?}/tasks/$id"
	echo "dropped $id"
	;;
*)
	sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'
	exit 1
	;;
esac
