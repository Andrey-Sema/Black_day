#!/usr/bin/env bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(dirname "$here")"
prefix="${BD_RANGED_OUTPUT:-$root/production-r43}"
mkdir -p "$prefix/log" "$prefix/frames" "$prefix/atlases"
fail=0
for role in archer crossbowman pavise; do
    for side in erenwald sarven; do
        id="${side}_${role}"
        [[ -z ${1:-} || "$role" = "$1" ]] || continue
        [[ -z ${2:-} || "$side" = "$2" ]] || continue
        [[ ! -f "$prefix/log/$id.complete" ]] || continue
        if blender -b -t 2 --python-exit-code 7 -P "$here/render_ranged.py" -- \
            --kind "$role" --faction "$side" --atlas --resume --strict --samples 12 --sample-scale 2 \
            --out "$prefix/frames" --blend --blend-actions > "$prefix/log/$id.log" 2>&1 \
            && python3 "$here/pack_ranged.py" "$prefix/frames" "$prefix/atlases" \
                --kind "$role" --faction "$side" > "$prefix/log/$id.pack.log" 2>&1; then
            printf '%s\n' "$id" > "$prefix/log/$id.complete"
            printf 'Rendered and packed %s\n' "$id"
        else
            printf 'FAILED %s; inspect its bake/pack logs, continuing elsewhere\n' "$id"
            fail=1
        fi
    done
done
exit "$fail"
