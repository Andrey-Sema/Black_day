#!/usr/bin/env bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
prefix="${BD_RANGED_OUTPUT:? set BD_RANGED_OUTPUT to an isolated workspace}"
mkdir -p "$prefix/log" "$prefix/frames" "$prefix/atlases"
fail=0
for role in arquebusier slinger; do
    for faction in erenwald sarven; do
        id="${faction}_${role}"
        [[ -z ${1:-} || "$role" = "$1" ]] || continue
        [[ -z ${2:-} || "$faction" = "$2" ]] || continue
        [[ ! -f "$prefix/log/$id.complete" ]] || continue
        if blender -b -t 1 --python-exit-code 7 -P "$here/render_wave2.py" -- \
              --kind "$role" --faction "$faction" --atlas --resume --strict \
              --samples 12 --sample-scale 2 --out "$prefix/frames" --blend --blend-actions \
              > "$prefix/log/$id.log" 2>&1 \
           && python3 "$here/pack_wave2.py" "$prefix/frames" "$prefix/atlases" \
                 --kind "$role" --faction "$faction" > "$prefix/log/$id.pack.log" 2>&1; then
            echo "$id" > "$prefix/log/$id.complete"
            echo "Rendered and packed $id"
        else
            fail=1
            echo "FAILED $id (retained independent progress)"
        fi
    done
done
exit "$fail"
