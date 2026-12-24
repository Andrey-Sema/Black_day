#!/usr/bin/env bash
# Original canonical checkout, R1 wall/gate raw work, immutable packed R1 gates
# from d5dde500, R2 wall work, R2b refined export, output directory.
set -euo pipefail
if [[ $# != 6 ]]; then
  echo "Usage: $0 ORIGINAL R1_WORK IMMUTABLE_R1_GATES R2_WORK R2B_EXPORT WORK" >&2
  exit 2
fi
repo=$(realpath "$1"); R1=$(realpath "$2"); prior=$(realpath "$3"); R2=$(realpath "$4")
final=$(realpath "$5"); local=$(realpath -m "$6")
scripts=$(cd "$(dirname "$0")" && pwd); CANON=$(cd "$scripts/.." && pwd)
R2_SOURCE="$CANON/outer_damage_crown_r2"; R2B_SOURCE="$CANON/outer_damage_crown_r2b"
legacy="$local/legacy"; raw="$local/raw"; old_raw="$R1/raw"; owner="$CANON/outer_damage_crown/ownership/castle_1_gate_owned.png"
support="$R2/west_support_native_L8.png"; pins="$scripts/final_crown_wall_inputs.json"
mkdir -p "$legacy" "$raw" "$local/qa"
cp "$scripts/bake_gate_pair_layers_all.py" "$legacy/"
ln -sfn "$CANON/gate_pair_actors.py" "$legacy/gate_pair_actors.py"
ln -sfn "$CANON/outer_damage_star/gate_pair_ruin.py" "$legacy/gate_pair_ruin.py"
ln -sfn "$CANON/outer_damage_crown" "$legacy/outer_damage_crown"
python3 "$scripts/preflight_crown_r2.py" --repo="$repo" --legacy="$legacy" --r1="$R1" --r1-gates="$prior" \
  --r2="$R2" --r2-render="$R2_SOURCE/outer_crown_r2_render.py" --bank-helper="$R2B_SOURCE/crown_west_bank.py" \
  --footing-helper="$R2_SOURCE/crown_west_footing.py" --owner="$owner" --r2b="$final" --support="$support" --recipe-dir="$scripts"
python3 - "$raw" "$old_raw" "$scripts/crown_actor_cache_origin.json" <<'PY'
import json,shutil,sys
from pathlib import Path
r,p,proof=map(Path,sys.argv[1:]);m=json.loads(proof.read_text())
for gate,files in m['actor_inputs'].items():
    (r/gate).mkdir(parents=True,exist_ok=True)
    for name in list(files)+['wall_intact.png','mask_intact.npz']:
        shutil.copyfile(p/gate/name,r/gate/name)
PY
# Original Crown R2 light static sources: exact prior renderer, actor cache.
# PACK_ONLY=1 requires complete actual retained new raw caches, no Blender.
if [[ "${PACK_ONLY:-0}" != 1 ]]; then
  blender -b -t 3 --python-exit-code 1 -P "$scripts/bake_crown_light_r2.py" -- \
    --repo="$repo" --pilot="$R2" --recipes="$legacy" --castle=1 --state=light \
    --base-bake="$legacy/bake_gate_pair_layers_all.py" --r2-render="$R2_SOURCE/outer_crown_r2_render.py" \
    --actor-proof="$scripts/crown_actor_cache_origin.json" --plan="$R2/crown_1.json" --out="$raw" --samples=10 >"$local/qa/light.log" 2>&1
  for gate in front9 front16 rear9 rear16; do grep -q "GATE LAYERS 1 crown $gate light" "$local/qa/light.log"; done
  # Canonical geometry is never rebuilt for separate stock/actor visibility:
  # one gate at a time, full depth witness then exact conservative whole-cull.
  for gate in front9 front16 rear9 rear16; do
    blender -b -t 2 --python-exit-code 1 -P "$scripts/bake_crown_full_gate_r2.py" -- \
      --repo="$repo" --pilot="$R2" --recipes="$legacy" --castle=1 --state=heavy --gates="$gate" \
      --base-bake="$legacy/bake_gate_pair_layers_all.py" --r2-render="$R2_SOURCE/outer_crown_r2_render.py" \
      --actor-proof="$scripts/crown_actor_cache_origin.json" --plan="$R2/crown_2.json" --out="$raw" --samples=10 --whole-only=1 >"$local/qa/heavy-$gate.log" 2>&1
    grep -q "GATE LAYERS 1 crown $gate heavy" "$local/qa/heavy-$gate.log"
  done
  for state in even odd all; do
    blender -b -t 2 --python-exit-code 1 -P "$scripts/bake_crown_zero_r2.py" -- \
      --repo="$repo" --pilot="$final" --recipes="$legacy" --castle=1 --state="$state" \
      --base-bake="$legacy/bake_gate_pair_layers_all.py" --actor-proof="$scripts/crown_actor_cache_origin.json" \
      --bank-helper="$R2B_SOURCE/crown_west_bank.py" --footing-helper="$R2_SOURCE/crown_west_footing.py" \
      --plan="$R1/crown_$state.json" --bank-plan="$R1/crown_2.json" --out="$raw" --samples=10 --whole-only=1 \
      --carve="$final/cutaway_$state.png" >"$local/qa/zero-$state.log" 2>&1
    for gate in front9 front16 rear9 rear16; do grep -q "GATE LAYERS 1 crown $gate $state" "$local/qa/zero-$state.log"; done
  done
fi
python3 - "$raw" "$scripts/crown_gate_dependency_pins.json" <<'PY'
import hashlib,json,sys
from pathlib import Path
r,m=map(Path,sys.argv[1:])
for g,fs in json.loads(m.read_text())['r2_actual_light_cache'].items():
    for n,s in fs.items():assert hashlib.sha256((r/g/n).read_bytes()).hexdigest()==s,(g,n,'R2 light cache differs')
print('R2 light actual raw SHA exact')
PY
export repo R1 prior R2 final local scripts CANON R2_SOURCE R2B_SOURCE legacy raw old_raw owner support pins
bash "$scripts/pack_crown_r2_gate_packet.sh"
