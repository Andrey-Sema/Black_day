#!/usr/bin/env bash
# Command-parity witness for the field's drift (FieldDrift) against FieldLife's drift at a
# baseline commit, and a paired CPU probe; no graphical display. Usage:
#   tools/drift_witness/run.sh [BASELINE]   (default: the main before the drift seeds were kept)
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
BASELINE=${1:-22bddb30a53bc42bb82963dc033881372386cdba}
GODOT=${GODOT:-godot}
if [[ -d /dev/shm && -w /dev/shm ]]; then
	T=$(mktemp -d /dev/shm/blackday-drift.XXXXXX)
else
	T=$(mktemp -d)
fi
trap 'rm -rf "$T"' EXIT
cd "$T"
mkdir data cache config
export XDG_DATA_HOME="$T/data" XDG_CACHE_HOME="$T/cache" XDG_CONFIG_HOME="$T/config"
printf 'config_version=5\n' > project.godot
for f in "$HERE"/*.gd.in; do
	cp "$f" "$(basename "$f" .in)"
done
git -C "$ROOT" show "$BASELINE:src/view/art/field_life.gd" > original.gd.txt
# FieldLife's redraw pace (0.26.1) compiles with it.
if git -C "$ROOT" cat-file -e "$BASELINE:src/view/art/redraw_pace.gd" 2>/dev/null; then
	git -C "$ROOT" show "$BASELINE:src/view/art/redraw_pace.gd" > redraw_pace.gd
fi
python3 - "$ROOT" <<'PY'
from pathlib import Path
import sys

root = Path(sys.argv[1])
# Before: FieldLife's own drift at the baseline, drawing on the probe; the rest of FieldLife
# compiles as it is (its sky only, never added to a tree).
before = Path('original.gd.txt').read_text().replace('FieldLife', 'FieldLifeBefore')
before = before.replace('\n\t_drift(canvas)\n', '\n')
for method in ('_drift', '_leaves', '_ash', '_summer'):
    before = before.replace(f'func {method}(canvas: Node2D', f'func {method}(canvas: DriftProbe')
Path('field_life_before.gd').write_text(before)
# After: FieldDrift as it is now, drawing on the probe, with FieldLife's hash copied in.
after = (root / 'src/view/art/field_drift.gd').read_text().replace('FieldDrift', 'FieldDriftAfter')
after = after.replace('canvas: Node2D', 'canvas: DriftProbe')
after = after.replace(
    'return FieldLife._h(seed, salt)',
    'return float(absi(hash(Vector2i(seed, salt))) % 100003) / 100003.0',
)
if 'FieldLife.' in after or ': Node2D' in after:
    sys.exit('field_drift.gd uses more of the game than the witness copies')
Path('field_drift_after.gd').write_text(after)
PY

"$GODOT" --headless --editor --import --quit > import.log 2>&1
if grep -E 'Parse Error|Compile Error|Failed to load script' import.log; then exit 1; fi
timeout 1200 "$GODOT" --headless --script res://witness.gd 2>&1 | tee witness.log
if grep -E 'SCRIPT ERROR|ERROR:|MISMATCH' witness.log; then exit 1; fi
grep -q '^parity ' witness.log
