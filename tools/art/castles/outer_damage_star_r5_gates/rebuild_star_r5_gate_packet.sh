#!/usr/bin/env bash
# Args: original canonical checkout (7812122), R2, R3, R4 gate work,
# final R5 wall export, genuine physical support L8, endcap plan, output.
set -euo pipefail
if [[ $# != 8 ]]; then
  echo "Usage: $0 ORIGINAL R2 R3 R4_GATES R5_WALLS SUPPORT_L8 ENDCAP_PLAN WORK" >&2
  exit 2
fi
repo=$(realpath "$1"); R2=$(realpath "$2"); R3=$(realpath "$3"); R4=$(realpath "$4")
final=$(realpath "$5"); support=$(realpath "$6"); ENDCAPS=$(realpath "$7"); local=$(realpath -m "$8")
scripts=$(cd "$(dirname "$0")" && pwd); LEGACY="$scripts/../outer_damage_star"
WALLS="$scripts/../outer_damage_star_r5_walls"; SUP="$scripts/../outer_damage_star_r5_support"
GARDEN="$scripts/../outer_damage_star_r5_garden"; owner="$scripts/../outer_damage_star_walls/ownership/castle_2_gate_owned.png"
DOC="$scripts/../../../../docs/art/outer_damage"
raw="$local/raw"; manifest="$scripts/rim-final-r5-wall-inputs.sha256.json"; garden="$final"
old="$R4/production"; old_raw="$R4/initial-raw"
mkdir -p "$raw" "$local/qa"
python3 "$scripts/preflight_star_r5.py" --repo="$repo" --r2="$R2" --r3="$R3" --r4="$R4" --r5="$final" \
  --support="$support" --endcap-plan="$ENDCAPS" --legacy="$LEGACY" --endcap="$WALLS/star_r5_endcaps.py" \
  --support-helper="$SUP/star_west_footing.py" --garden-helper="$GARDEN/star_west_garden_rim.py" --owner="$owner" \
  --proof="$DOC/star-r5-static-ray-provenance.json" --wall-manifest="$manifest" --actor-manifest="$scripts/star-r5-actor-cache-proof.json"
python3 - "$raw" "$old_raw" "$scripts/star-r5-actor-cache-proof.json" <<'PY'
import json, shutil, sys
from pathlib import Path
r,old,manifest=map(Path,sys.argv[1:])
for gate,files in json.loads(manifest.read_text())['immutable'].items():
    (r/gate).mkdir(parents=True,exist_ok=True)
    for name in files:
        shutil.copyfile(old/gate/name,r/gate/name)
PY
# Only serial whole-object rendering. PACK_ONLY=1 uses a complete actual
# previously generated R5 raw directory; it still runs the strict proofs.
if [[ "${PACK_ONLY:-0}" != 1 ]]; then
  for gate in front9 front16 rear9 rear16; do
    blender -b -t 2 --python-exit-code 1 -P "$scripts/bake_star_gates_r5.py" -- \
      --repo="$repo" --pilot="$R3" --recipes="$LEGACY" --r4-recipes="$LEGACY" \
      --base-bake="$LEGACY/bake_gate_pair_layers_all.py" --castle=2 --state=heavy --gates="$gate" \
      --plan="$R3/star_2.json" --out="$raw" --samples=10 --whole-only=1 \
      --prior-full-proof="$scripts/receipts/front9-fullscene-prior-proof.npz" >"$local/qa/heavy-$gate.log" 2>&1
    grep -q "GATE LAYERS 2 star $gate heavy" "$local/qa/heavy-$gate.log"
  done
  for state in even odd all; do
    blender -b -t 2 --python-exit-code 1 -P "$scripts/bake_star_zero_r5.py" -- \
      --repo="$repo" --pilot="$final" --recipes="$LEGACY" --base-bake="$LEGACY/bake_gate_pair_layers_all.py" \
      --castle=2 --state="$state" --plan="$R2/ruin_$state.json" --bank-plan="$R2/star_2.json" \
      --carve="$final/cutaway_$state.png" --endcap-helper="$WALLS/star_r5_endcaps.py" --endcap-plan="$ENDCAPS" \
      --support-helper="$SUP/star_west_footing.py" --garden-helper="$GARDEN/star_west_garden_rim.py" \
      --out="$raw" --samples=10 --whole-only=1 >"$local/qa/zero-$state.log" 2>&1
    for gate in front9 front16 rear9 rear16; do grep -q "GATE LAYERS 2 star $gate $state" "$local/qa/zero-$state.log"; done
  done
fi
export repo R2 R3 R4 final support local scripts LEGACY WALLS SUP GARDEN owner DOC raw manifest garden old old_raw
bash "$scripts/pack_star_r5_gate_packet.sh"
