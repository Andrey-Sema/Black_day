#!/usr/bin/env bash
# Opt-in developer proof. Three separate processes, one new isolated profile.
# No real user saves, test grants, modified scenario data or generated receipts.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
GODOT="${GODOT:-godot}"
QA="tools/qa/strategic_chapter_real"
PREP=battery
ROUTE=north
IMPORT=0
for argument in "$@"; do
	case "$argument" in
		--prep=balanced|--prep=battery) PREP="${argument#--prep=}" ;;
		--route=north|--route=south) ROUTE="${argument#--route=}" ;;
		--import) IMPORT=1 ;;
		*) echo "Usage: GODOT=godot $0 [--prep=battery|balanced] [--route=north|south] [--import]" >&2; exit 2 ;;
	esac
done
command -v python3 >/dev/null || { echo 'python3 is required for JSON output validation.' >&2; exit 2; }
command -v "$GODOT" >/dev/null || { echo "Godot unavailable: $GODOT" >&2; exit 2; }
WORK="$(mktemp -d "${TMPDIR:-/tmp}/black-day-real-chapter.XXXXXX")"
mkdir -p "$WORK/home" "$WORK/data" "$WORK/config" "$WORK/cache" "$WORK/appdata" "$WORK/logs"
# Git Bash/MSYS also writes beneath isolated APPDATA. No existing profile is read.
if command -v cygpath >/dev/null 2>&1; then
	export APPDATA="$(cygpath -w "$WORK/appdata")"
else
	export APPDATA="$WORK/appdata"
fi
export HOME="$WORK/home" XDG_DATA_HOME="$WORK/data" XDG_CONFIG_HOME="$WORK/config" XDG_CACHE_HOME="$WORK/cache"
echo "Isolated QA output: $WORK"
echo "PREP=$PREP ROUTE=$ROUTE"
cd "$ROOT"
if [ ! -f project.godot ]; then
	echo "Run from the repository checkout containing the project." >&2
	exit 2
fi
# Avoid an unbounded scene on a script/runtime regression where Godot does not quit.
# GNU timeout is available on Linux; gtimeout is the equivalent on macOS.
LIMIT=()
if command -v timeout >/dev/null 2>&1; then
	LIMIT=(timeout 1200)
elif command -v gtimeout >/dev/null 2>&1; then
	LIMIT=(gtimeout 1200)
fi
if [ "$IMPORT" = 1 ]; then
	"$GODOT" --headless --path . --import 2>&1 | tee "$WORK/logs/import.log"
	if grep -Eq '^SCRIPT ERROR:|^ERROR:' "$WORK/logs/import.log"; then
		echo 'Import reported errors.' >&2
		exit 1
	fi
fi
run_scene() {
	local scene="$1"; shift
	local status=0
	${LIMIT[@]+"${LIMIT[@]}"} "$GODOT" --headless --path . "res://$QA/$scene.tscn" -- "$@" 2>&1 | tee "$WORK/logs/$scene.log" || status=$?
	if [ "$status" -ne 0 ]; then
		echo "$scene stopped with exit $status; inspect actual verdict/errors in $WORK/logs/$scene.log" >&2
		return "$status"
	fi
	if grep -Eq '^SCRIPT ERROR:|^ERROR:' "$WORK/logs/$scene.log"; then
		echo "$scene reported engine/script errors; no full pass claimed." >&2
		return 1
	fi
}
run_scene prologue "--prep=$PREP"
# Parse exact observed signed run/slot. Missing exit (e.g. actual held secret ending)
# stops at this successful disposition; never start a synthetic road.
readarray -t ENTRY < <(python3 - "$WORK/logs/prologue.log" <<'PY'
import json, pathlib, sys
rows=[json.loads(line.split(" ",1)[1]) for line in pathlib.Path(sys.argv[1]).read_text(encoding="utf-8").splitlines() if line.startswith("REAL_EVACUATED ")]
if len(rows)!=1:
    raise SystemExit("No unique authenticated evacuation: road verification cannot continue.")
for key in ("run","slot"):
    print(rows[0][key])
PY
)
[ "${#ENTRY[@]}" -eq 2 ] || { echo "No authenticated road opening; inspect $WORK." >&2; exit 1; }
# Preserve this run's exact newly generated opening for diagnostic comparisons.
# It is an output, never a shipped fixture or an input copied into another slot.
archive_slot() {
	python3 - "$WORK" "${ENTRY[0]}" "${ENTRY[1]}" "$1" <<'PY'
import hashlib, pathlib, re, shutil, sys
root=pathlib.Path(sys.argv[1]).resolve()
run,slot,filename=sys.argv[2:]
if not re.fullmatch(r"[a-zA-Z0-9_-]+",run) or not re.fullmatch(r"[a-zA-Z0-9_-]+",slot):
    raise SystemExit("Unexpected signed slot identifier.")
matches=[p for p in root.rglob(slot+".json") if p.parent.name==run and p.parent.parent.name=="story-campaign"]
if len(matches)!=1 or root not in matches[0].resolve().parents:
    raise SystemExit("No unique fresh QA slot to preserve.")
target=root/filename
shutil.copyfile(matches[0],target)
target.chmod(0o600)
print("Fresh QA output archive",filename,hashlib.sha256(target.read_bytes()).hexdigest())
PY
}
archive_slot initial-road.json
run_scene road "--run=${ENTRY[0]}" "--slot=${ENTRY[1]}" "--route=$ROUTE"
archive_slot goal-road.json
# Candidate comes only from an actual legal quote at the observed end of the road.
readarray -t BASE < <(python3 - "$WORK/logs/road.log" <<'PY'
import json, pathlib, sys
rows=[json.loads(line.split(" ",2)[2]) for line in pathlib.Path(sys.argv[1]).read_text(encoding="utf-8").splitlines() if line.startswith("SURVEY ROUTE ")]
if len(rows)!=1 or not rows[0].get("goal"):
    raise SystemExit("No unique actual road goal.")
row=rows[0]
candidate=row.get("training_candidate",{})
if not candidate.get("id") or not candidate.get("quote",{}).get("ok"):
    raise SystemExit("Reached actual goal, but no currently eligible promotion; nothing fabricated.")
for value in (row["run"],row["slot"],row["gold"],row["minute"],candidate["id"]):
    print(value)
PY
)
[ "${#BASE[@]}" -eq 5 ] || { echo "No actual promotion candidate; chapter proof may be partial. Inspect $WORK." >&2; exit 1; }
run_scene training "--run=${BASE[0]}" "--slot=${BASE[1]}" "--gold=${BASE[2]}" "--minute=${BASE[3]}" "--squad=${BASE[4]}"
archive_slot trained-road.json
python3 - "$WORK/logs/training.log" <<'PY'
import json,pathlib,sys
rows=[json.loads(line.split(" ",1)[1]) for line in pathlib.Path(sys.argv[1]).read_text(encoding="utf-8").splitlines() if line.startswith("ACTUAL_TRAINING_DONE ")]
if len(rows)!=1 or not rows[0].get("reopened_equal"):
    raise SystemExit("No unique signed promotion proof.")
print("AUTHORED CHAPTER AND TRAINING: actual scripted native proof complete")
PY
echo "QA-only signed profile and logs retained at $WORK (not the player's data)."
