#!/bin/bash
set -eu
work=$(cat work)
export XDG_DATA_HOME=$work/tempdata/rel-$1
name=results/rel-$1; shift
python3 timed.py "$name.cpu" "$work"/release/morale.x86_64 --headless --quit-after 8 -- "$@" >"$name.log" 2>&1 || { tail -20 "$name.log"; exit 1; }
if grep -q 'ERROR:\|SCRIPT ERROR:' "$name.log"; then head -30 "$name.log"; exit 1; fi
grep -q '^RELEASE_PROBE .*debug=false native=true template=true' "$name.log" || { head -20 "$name.log";exit 1; }
grep '^HELPERS ' "$name.log" | cut -c9- > "$name.jsonl"
test -s "$name.jsonl" || { head -30 "$name.log"; exit 1; }
tail -1 "$name.jsonl"
