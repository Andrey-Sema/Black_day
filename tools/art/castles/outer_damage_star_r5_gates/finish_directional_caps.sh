#!/usr/bin/env bash
# Called by the portable pack driver. Keep exact corrected sources separate.
set -euo pipefail
pilot="$local/pilot"; output="$local/final"
stem=castle_2_gate_pairs
ghost=(python3 "$scripts/verify_west_mixed_ghost.py" --raw="$raw")
if "${ghost[@]}" --packed="$output" --out="$local/star-r5-real-mixed-regression.json"; then
    echo 'Expected physical normal-source regression not reproduced' >&2; exit 1
fi
if "${ghost[@]}" --packed="$output" --split-end --out="$local/star-r5-real-mixed-with-split.json"; then
    echo 'Expected four residual opaque AA texels not reproduced' >&2; exit 1
fi
python3 - "$local" <<'PY'
from pathlib import Path
import json,sys
a=Path(sys.argv[1])
before=json.loads((a/'star-r5-real-mixed-regression.json').read_text())
split=json.loads((a/'star-r5-real-mixed-with-split.json').read_text())
assert before['unsupported_row_pixels']==17 and split['unsupported_row_pixels']==4
assert before['actual_bank_rays_used'] and split['actual_bank_rays_used']
PY
correction=(python3 "$scripts/patch_star_adjacent_seam_bank.py" --raw="$raw" --repo="$repo" --packer="$scripts/pack_star_gate_r5.py" --pilot="$pilot" --owner="$owner" --support="$support" --garden-dir="$garden")
"${correction[@]}" --source="$output" --out="$local/final-seam" --proof="$local/star-r5-seam-aa-proof.json"
"${correction[@]}" --source="$local/repeat" --out="$local/repeat-seam" --proof="$local/repeat-seam/proof.json"
"${ghost[@]}" --packed="$local/final-seam" --split-end --out="$local/star-r5-real-mixed-corrected-with-split.json"
python3 "$scripts/verify_directional_split.py" --packed="$local/final-seam" --raw="$raw" --out="$local/star-r5-directional-split-corrected-proof.json"
enable=(python3 "$scripts/enable_star_directional_contract.py" --mixed-proof="$local/star-r5-real-mixed-corrected-with-split.json" --split-proof="$local/star-r5-directional-split-corrected-proof.json")
"${enable[@]}" --source="$local/final-seam" --out="$local/publish"
"${enable[@]}" --source="$local/repeat-seam" --out="$local/repeat-publish"
for f in "$stem.png" "$stem.json" "${stem}_underlay.png"; do cmp "$local/publish/$f" "$local/repeat-publish/$f";done
python3 "$scripts/verify_support_after_pack.py" --repo="$repo" --packer="$scripts/pack_star_gate_r5.py" --pilot="$pilot" --raw="$raw" --packed="$local/publish" --prior="$old" --support="$support" --garden-dir="$garden" --out="$local/star-r5-published-support-proof.json"
python3 "$LEGACY/qa_star_pairs.py" --repo="$repo" --pilot="$pilot" --raw="$raw" --packed="$local/publish" --packer="$scripts/pack_star_gate_r5.py" --out="$local/star-r5-published-gate-qa.json"
python3 "$scripts/verify_directional_split.py" --packed="$local/publish" --raw="$raw" --out="$local/star-r5-all-directional-split-proof.json" --include-east
python3 "$scripts/audit_star_west_mixed.py" --assets="$local/publish" --out="$local/mixed-review-final" --directional-split
python3 "$scripts/review_star_known_mixed.py" --before="$old" --normal="$output" --corrected="$local/publish" --out="$local/mixed-review-final"
for z in 0.65 1.05; do python3 "$scripts/gate_pair_preview.py" --assets="$local/publish" --castle=2 --zoom="$z" --output="$local/star-r5-published-pairs-$z.png";done
sha256sum "$local/publish/$stem.png" "$local/publish/$stem.json" "$local/publish/${stem}_underlay.png" "$pilot/export/castle_2_heavy.png" >"$local/star-r5-publish.sha256"
