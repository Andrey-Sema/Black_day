#!/usr/bin/env bash
# Called by the portable driver with validated input paths.
set -euo pipefail
garden_pack=(--protected-garden-dir="$garden"); garden_verify=(--garden-dir="$garden")
pilot="$local/pilot"; out="$local/final"; mkdir -p "$pilot/export" "$out" "$local/golden" "$local/repeat"
python3 - "$final" "$manifest" <<'PY'
from pathlib import Path
import json,hashlib,sys
root=Path(sys.argv[1]);m=json.loads(Path(sys.argv[2]).read_text())
for name,sha in m.items():assert hashlib.sha256((root/name).read_bytes()).hexdigest()==sha,name
PY
for f in 2_even.webp 2_odd.webp 2_all.webp castle_2_light.png; do cp "$final/$f" "$pilot/export/$f"; done
for s in even odd all; do cp "$final/cutaway_$s.png" "$pilot/cutaway_$s.png";done
python3 "$scripts/project_shipped_before.py" --repo="$repo" --packer="$scripts/pack_star_gate_r5.py" --previous="$old/castle_2_heavy.png" --raw="$raw"
sha=$(sha256sum "$final/castle_2_heavy.png" | cut -d' ' -f1)
python3 "$scripts/patch_star_full_gate_decks.py" --repo="$repo" --source="$final/castle_2_heavy.png" --sha256="$sha" --raw="$raw" --owner="$owner" --out="$pilot/export"
(cd "$pilot/export"; grep "castle_2_heavy.png$" "$scripts/production.sha256" | sha256sum -c -)
python3 "$scripts/review_star_full_decks.py" --raw="$raw" --out="$local"
python3 "$scripts/review_patched_heavy_atlas.py" --repo="$repo" --packer="$scripts/pack_star_gate_r5.py" --before="$old/castle_2_heavy.png" --after="$pilot/export/castle_2_heavy.png" --raw="$raw" --out="$local"
python3 "$scripts/verify_actual_zero_rays.py" --raw="$raw" --repo="$repo" --pilot="$pilot" --out="$local/star-r5-actual-zero-ray-proof.json"
python3 "$scripts/static_ray_provenance.py" --repo="$repo" --raw="$raw" --old-raw="$old_raw" --legacy-recipes="$LEGACY" --plans="$R2" --endcap="$WALLS/star_r5_endcaps.py" --support="$SUP/star_west_footing.py" --garden="$GARDEN/star_west_garden_rim.py" --wall-manifest="$manifest" --out="$local/star-r5-static-ray-provenance.json"
python3 "$scripts/audit_support_projection.py" --repo="$repo" --packer="$scripts/pack_star_gate_r5.py" --pilot="$pilot" --raw="$raw" --support="$support" "${garden_verify[@]}" --out="$local/star-r5-support-projection.json"
pack=(python3 "$scripts/pack_star_gate_r5.py" --repo="$repo" --pilot="$pilot" --raw="$raw" --castle=2 --gate-stock-owner="$owner" --protected-support="$support" "${garden_pack[@]}")
"${pack[@]}" --output="$local/golden" --cleanup-report="$local/golden/cleanup.json" --skip-zero-cleanup
"${pack[@]}" --output="$out" --cleanup-report="$local/star-r5-zero-cleanup-counts.json"
"${pack[@]}" --output="$local/repeat" --cleanup-report="$local/repeat/cleanup.json"
stem=castle_2_gate_pairs
for f in "$stem.png" "$stem.json" "${stem}_underlay.png"; do cmp "$out/$f" "$local/repeat/$f";done
cmp "$out/$stem.png" "$old/$stem.png"
python3 "$scripts/verify_star_r5_zero_cleanup.py" --golden="$local/golden" --candidate="$out" --pilot="$pilot" --raw="$raw" --owner="$owner" --support="$support" "${garden_verify[@]}" --repo="$repo" --packer="$scripts/pack_star_gate_r5.py" --output="$local/star-r5-zero-cleanup-proof.json"
python3 "$scripts/verify_support_after_pack.py" --repo="$repo" --packer="$scripts/pack_star_gate_r5.py" --pilot="$pilot" --raw="$raw" --packed="$out" --prior="$old" --support="$support" "${garden_verify[@]}" --out="$local/star-r5-final-support-proof.json"
python3 "$LEGACY/qa_star_pairs.py" --repo="$repo" --pilot="$pilot" --raw="$raw" --packed="$out" --packer="$scripts/pack_star_gate_r5.py" --out="$local/star-r5-gate-qa.json"
for z in 0.65 1.05; do python3 "$scripts/gate_pair_preview.py" --assets="$out" --castle=2 --zoom="$z" --output="$local/star-r5-pairs-$z.png";done
"${pack[@]}" --ownership-only --output="$local/measured-owner" --cleanup-report="$local/measured-owner/cleanup.json"
python3 "$LEGACY/qa_star_pair_edges.py" --packed="$out" --existing-owner="$owner" --measured-owner="$local/measured-owner/castle_2_gate_owned.png" --output="$local/all-pair-edge-review"
python3 "$scripts/audit_star_west_mixed.py" --assets="$out" --out="$local/mixed-review"
sha256sum "$out/$stem.png" "$out/$stem.json" "$out/${stem}_underlay.png" "$pilot/export/castle_2_heavy.png" >"$local/star-r5-gates.sha256"
# Retain the initial regression, then prove the exact safe four-pixel bank AA
# correction plus authored leading-tall/trailing-low split. Any other result
# fails the production gate, rather than weakening the test.
bash "$scripts/finish_directional_caps.sh"
cp "$pilot/export/castle_2_heavy.png" "$local/publish/"
(cd "$local/publish"; sha256sum -c "$scripts/production.sha256")
