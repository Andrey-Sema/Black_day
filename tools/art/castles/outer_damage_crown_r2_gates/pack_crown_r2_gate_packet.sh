#!/usr/bin/env bash
# Generated work only; called after exact portable preflight.
set -euo pipefail
src="$final";if [[ -d "$final/export" ]]; then src="$final/export";fi
pilot="$local/gate-full-pilot";out="$local/gate-full-final"
mkdir -p "$pilot/export" "$out" "$local/gate-full-golden" "$local/gate-full-repeat"
python3 - "$final" "$pins" <<'PY'
import hashlib,json,sys
from pathlib import Path
p=Path(sys.argv[1]);m=json.loads(Path(sys.argv[2]).read_text())
for name,sha in m.items():assert hashlib.sha256((p/name).read_bytes()).hexdigest()==sha,name
print('Exact pinned Crown source',len(m))
PY
for f in 1_even.webp 1_odd.webp 1_all.webp castle_1_light.png;do cp "$src/$f" "$pilot/export/$f";done
for s in even odd all;do cp "$final/cutaway_$s.png" "$pilot/cutaway_$s.png";done
python3 "$scripts/project_crown_source_before.py" --repo="$repo" --packer="$scripts/pack_crown_gate_full_r2.py" --previous="$src/castle_1_heavy.png" --raw="$raw"
sha=$(sha256sum "$src/castle_1_heavy.png" |cut -d' ' -f1)
python3 "$scripts/patch_crown_full_gate_decks.py" --repo="$repo" --source="$src/castle_1_heavy.png" --sha256="$sha" --raw="$raw" --owner="$owner" --out="$pilot/export"
python3 "$scripts/review_crown_full_decks.py" --raw="$raw" --out="$local"
python3 "$scripts/review_patched_crown_heavy.py" --repo="$repo" --packer="$scripts/pack_crown_gate_full_r2.py" --before="$src/castle_1_heavy.png" --after="$pilot/export/castle_1_heavy.png" --raw="$raw" --out="$local"
python3 "$scripts/verify_crown_actual_live_rays.py" --raw="$raw" --prior="$old_raw" --out="$local/crown-r2-heavy-actual-ray-proof.json"
python3 "$scripts/verify_crown_actual_zero_rays.py" --raw="$raw" --repo="$repo" --pilot="$pilot" --out="$local/crown-r2-zero-actual-ray-proof.json"
python3 "$scripts/crown_zero_provenance.py" --repo="$repo" --raw="$raw" --prior="$old_raw" --legacy="$legacy" --plans="$R1" --bank-plan="$R1/crown_2.json" --bank-helper="$R2B_SOURCE/crown_west_bank.py" --footing-helper="$R2_SOURCE/crown_west_footing.py" --pins="$pins" --out="$local/crown-r2-zero-provenance.json"
python3 "$scripts/audit_crown_support_projection.py" --repo="$repo" --packer="$scripts/pack_crown_gate_full_r2.py" --pilot="$pilot" --raw="$raw" --support="$support" --out="$local/crown-r2-support-projection.json"
pack_raw="$local/gate-full-pack-raw"
python3 "$scripts/stage_crown_exact_east_color.py" --raw="$raw" --prior="$old_raw" --prior-proof="${scripts}/east_zero_cache_proof.json" --cut-scope="$scripts/crown_final_cut_scope.json" --actual-zero-proof="$local/crown-r2-zero-actual-ray-proof.json" --out="$pack_raw" --report="$local/crown-r2-exact-east-colour-selection.json"
pack=(python3 "$scripts/pack_crown_gate_full_r2.py" --repo="$repo" --pilot="$pilot" --raw="$pack_raw" --castle=1 --gate-stock-owner="$owner" --protected-support="$support")
"${pack[@]}" --output="$local/gate-full-golden" --cleanup-report="$local/gate-full-golden/cleanup.json" --skip-zero-cleanup
"${pack[@]}" --output="$out" --cleanup-report="$local/crown-r2-full-zero-cleanup-counts.json"
"${pack[@]}" --output="$local/gate-full-repeat" --cleanup-report="$local/gate-full-repeat/cleanup.json"
stem=castle_1_gate_pairs
for f in "$stem.png" "$stem.json" "${stem}_underlay.png";do cmp "$out/$f" "$local/gate-full-repeat/$f";done
cmp "$out/$stem.png" "$prior/$stem.png"
python3 "$scripts/verify_crown_full_zero_cleanup.py" --golden="$local/gate-full-golden" --candidate="$out" --pilot="$pilot" --raw="$pack_raw" --owner="$owner" --support="$support" --repo="$repo" --packer="$scripts/pack_crown_gate_full_r2.py" --output="$local/crown-r2-full-zero-cleanup-proof.json"
python3 "$scripts/verify_crown_support_after_pack.py" --repo="$repo" --packer="$scripts/pack_crown_gate_full_r2.py" --pilot="$pilot" --raw="$raw" --packed="$out" --prior="$prior" --support="$support" --out="$local/crown-r2-full-support-proof.json"
python3 "${scripts}/qa_crown_gate_r2.py" --repo="$repo" --pilot="$pilot" --raw="$raw" --packed="$out" --packer="$scripts/pack_crown_gate_full_r2.py" --actor-proof="${scripts}/crown_actor_cache_origin.json" --out="$local/crown-r2-full-gate-qa.json"
for z in 0.65 1.05; do python3 "$CANON/gate_pair_preview.py" --assets="$out" --castle=1 --zoom="$z" --output="$local/crown-r2-full-pairs-$z.png";done
"${pack[@]}" --output="$local/gate-full-measured-owner" --cleanup-report="$local/gate-full-measured-owner/cleanup.json" --ownership-only
python3 "${scripts}/qa_crown_gate_edges.py" --packed="$out" --existing-owner="$owner" --measured-owner="$local/gate-full-measured-owner/castle_1_gate_owned.png" --output="$local/gate-full-edge-review"
python3 "$scripts/audit_crown_unsupported_pieces.py" --repo="$repo" --packer="$scripts/pack_crown_gate_full_r2.py" --pilot="$pilot" --raw="$raw" --packed="$out" --prior="$prior" --owner="$owner" --support="$support" --out="$local/gate-full-source-audit"
python3 "$scripts/audit_crown_mixed_cases.py" --assets="$out" --out="$local/gate-full-mixed-review"
sha256sum "$out/$stem.png" "$out/$stem.json" "$out/${stem}_underlay.png" "$pilot/export/castle_1_heavy.png" >"$local/crown-r2-full-gates.sha256"

python3 "$scripts/audit_crown_mixed_boundary_rays.py" --packed="$out" --raw="$raw" --out="$local/gate-full-mixed-boundary"
python3 "$scripts/review_crown_gate_final.py" --heavy-review="$local" --old="$prior" --new="$out" --out="$local/final-review"
cp "$pilot/export/castle_1_heavy.png" "$out/"
(cd "$out"; sha256sum -c "$scripts/production.sha256")
