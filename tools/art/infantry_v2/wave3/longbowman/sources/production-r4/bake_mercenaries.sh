#!/usr/bin/env bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
out="${BD_RANGED_OUTPUT:?set BD_RANGED_OUTPUT to an isolated output directory}"
mkdir -p "$out/frames" "$out/atlases" "$out/log"
for role in longbowman arbalester; do
    for faction in erenwald sarven; do
        [[ -z ${1:-} || "$role" = "$1" ]] || continue
        [[ -z ${2:-} || "$faction" = "$2" ]] || continue
        id="${faction}_${role}"
        [[ ! -f "$out/log/$id.complete" ]] || continue
        blender -b -t 1 --python-exit-code 7 -P "$here/render_mercenaries.py" -- \
            --kind "$role" --faction "$faction" --atlas --resume --strict \
            --samples 12 --sample-scale 2 --out "$out/frames" --blend --blend-actions \
            > "$out/log/$id.log" 2>&1
        python3 "$here/pack_mercenaries.py" "$out/frames" "$out/atlases" \
            --kind "$role" --faction "$faction" > "$out/log/$id.pack.log" 2>&1
        printf '%s\n' "$id" > "$out/log/$id.complete"
    done
done
