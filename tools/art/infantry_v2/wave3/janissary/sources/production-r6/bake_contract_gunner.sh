#!/usr/bin/env bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
out="${BD_RANGED_OUTPUT:?set BD_RANGED_OUTPUT to an isolated working directory}"
mkdir -p "$out/frames" "$out/atlases" "$out/log"
for fac in erenwald sarven; do
    [[ -z ${1:-} || "$fac" = "$1" ]] || continue
    id="${fac}_janissary"
    [[ ! -f "$out/log/$id.complete" ]] || continue
    blender -b -t 1 --python-exit-code 7 -P "$here/render_contract_gunner.py" -- \
        --kind janissary --faction "$fac" --atlas --resume --strict \
        --samples 12 --sample-scale 2 --out "$out/frames" --blend --blend-actions \
        > "$out/log/$id.log" 2>&1
    python3 "$here/pack_contract_gunner.py" "$out/frames" "$out/atlases" \
        --kind janissary --faction "$fac" > "$out/log/$id.pack.log" 2>&1
    printf '%s\n' "$id" > "$out/log/$id.complete"
done
