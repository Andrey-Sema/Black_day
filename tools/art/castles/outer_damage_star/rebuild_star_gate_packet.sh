#!/usr/bin/env bash
# Arguments: original canonical checkout, R2 walls, R3 walls, empty output.
set -euo pipefail
ROOT=$(realpath "$1")
R2=$(realpath "$2")
R3=$(realpath "$3")
WORK=$(realpath -m "$4")
ART=$(cd "$(dirname "$0")" && pwd)
PILOT="$WORK/pilot"
OWNER="$ART/../outer_damage_star_walls/ownership/castle_2_gate_owned.png"
RAW="$WORK/initial-raw"
R4="$WORK/rear16-raw"
REVISED="$WORK/roof-cavity-inputs"
mkdir -p "$WORK" "$RAW" "$R4" "$REVISED/export" "$PILOT/export"
test -r "$ROOT/assets/art/fortress/keeps/2_intact.webp"
python3 "$ROOT/tools/art/castles/plan.py" star --out="$PILOT/star_intact.json"
for grade in 1 2; do
  ln -s "$R2/star_$grade.json" "$PILOT/star_$grade.json"
done
for state in even odd all; do
  ln -s "$R2/ruin_$state.json" "$PILOT/ruin_$state.json"
  ln -s "$R2/cutaway_$state.png" "$PILOT/cutaway_$state.png"
  ln -s "$R3/export/2_$state.webp" "$PILOT/export/2_$state.webp"
done
for grade in light heavy; do
  ln -s "$R3/export/castle_2_$grade.png" "$PILOT/export/castle_2_$grade.png"
done
for state in intact light heavy even odd all; do
  more=()
  case "$state" in
    intact) plan="$PILOT/star_intact.json";;
    light) plan="$PILOT/star_1.json";;
    heavy) plan="$PILOT/star_2.json";;
    *) plan="$PILOT/ruin_$state.json"
       more=("--carve=$PILOT/cutaway_$state.png" "--bank-plan=$PILOT/star_2.json");;
  esac
  blender -b -t 2 --python-exit-code 1 -P "$ART/bake_gate_pair_layers_all.py" -- \
    --repo="$ROOT" --pilot="$PILOT" --recipes="$ART" --castle=2 --state="$state" \
    --plan="$plan" --out="$RAW" --samples=10 "${more[@]}"
done
for key in front9 front16 rear9; do ln -s "$RAW/$key" "$R4/$key"; done
mkdir -p "$R4/rear16"
for path in "$RAW/rear16/"*; do
  name=${path##*/}
  case "$name" in
    geometry.json) cp "$path" "$R4/rear16/$name";;
    wall_heavy.png|mask_heavy.npz) continue;;
    *) ln -s "$path" "$R4/rear16/$name";;
  esac
done
for kind in even odd all; do
  ln -s "$PILOT/cutaway_$kind.png" "$REVISED/cutaway_$kind.png"
  ln -s "$PILOT/export/2_$kind.webp" "$REVISED/export/2_$kind.webp"
done
ln -s "$PILOT/export/castle_2_light.png" "$REVISED/export/castle_2_light.png"
blender -b -t 2 --python-exit-code 1 -P "$ART/bake_rear16_undercut.py" -- \
  --repo="$ROOT" --pilot="$PILOT" --recipes="$ART" --base-bake="$ART/bake_gate_pair_layers_all.py" \
  --castle=2 --state=heavy --gates=rear16 --plan="$PILOT/star_2.json" --out="$R4" --samples=10
python3 "$ART/patch_heavy_gate_deck.py" --repo="$ROOT" --packer="$ART/pack_gate_pair_layers_ruin_cleanup.py" \
  --previous "$PILOT" --old-raw "$RAW" --new-raw "$R4" --output "$REVISED/export"
python3 "$ART/pack_gate_pair_layers_ruin_cleanup.py" --repo="$ROOT" --pilot="$REVISED" --raw="$R4" \
  --output="$WORK/production" --castle=2 --gate-stock-owner "$OWNER"
cp "$REVISED/export/castle_2_heavy.png" "$WORK/production/"
(cd "$WORK/production"; sha256sum -c "$ART/production.sha256")
