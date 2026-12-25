#!/usr/bin/env bash
# Reproduce only the costume keeper atlas cells. Blender 4.3.2/Python 3/Pillow/NumPy.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
old="$(realpath "${1:?frozen W2 factions directory}")"
mkdir -p "${2:?output directory}"
out="$(cd "$2" && pwd)"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/bd-climb-costume.XXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
(
 cd "$here"
 sha256sum --check --quiet sources.sha256
)
for r in arquebusier slinger; do
 for f in erenwald sarven; do
  source="$here/sources/$r-$f"
  for v in front back; do
   args=()
   [[ "$v" != back ]] || args=(--blend --blend-actions)
   BD_INFANTRY_RIG="$source" blender -b -t 1 --python-exit-code 7 \
     -P "$source/render_wave2.py" -- --kind "$r" --faction "$f" --view "$v" \
     --poses climb:0,climb:1,climb:2,climb:3,climb:4,climb:5,idle:0,attack:0,hit:4,reload:3 \
     --mask-preview --strict --samples 12 --sample-scale 2 --out "$scratch/frames" "${args[@]}"
  done
 done
done
python3 "$here/splice_keepers.py" "$old" "$scratch/frames" "$out" \
  --baseline "$here/old-atlas-receipts.json" --report "$out/runtime-receipt.json"
for r in arquebusier slinger; do
 mkdir -p "$out/editable/$r"
 for f in erenwald sarven; do
  id="${f}_$r"
  cp "$scratch/frames/$id/$id.blend" "$out/editable/$r/$id.blend"
 done
done
