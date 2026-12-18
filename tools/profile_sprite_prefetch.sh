#!/usr/bin/env bash
# SoldierPrefetch A/B (tools/profile_sprite_prefetch.gd) with a WorkerThreadPool of 1 and of 2
# threads. The pool's size is read at startup, so each size runs in its own process with a
# temporary override.cfg (removed afterwards). Extra arguments go to the profiler, e.g.
#   tools/profile_sprite_prefetch.sh --frames=2400 --case=scroll/heavy
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
if [ -e override.cfg ]; then
	echo "override.cfg exists; move it away first" >&2
	exit 1
fi
trap 'rm -f override.cfg' EXIT
for threads in 1 2; do
	printf '[threading]\n\nworker_pool/max_threads=%d\n' "$threads" > override.cfg
	"$GODOT" --headless --path . -s res://tools/profile_sprite_prefetch.gd -- "$@" 2>&1 \
		| grep '^SOLDIER_PREFETCH '
done
