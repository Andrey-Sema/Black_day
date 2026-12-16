#!/usr/bin/env bash
# Isolated command-parity witness and paired CPU probe; no graphical display.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
BASELINE=${1:-e86ed85d11bfc0c575fd79235f73822a0056d931}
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
python3 - "$ROOT" <<'PY'
from pathlib import Path
import sys

root = Path(sys.argv[1])
for label, file in [('Before', Path('original.gd.txt')),
                    ('After', root / 'src/view/art/field_life.gd')]:
    source = file.read_text().replace('FieldLife', 'FieldLife' + label)
    source = source.replace('\n\t_drift(canvas)\n', '\n')
    for method in ('_drift', '_leaves', '_ash', '_summer'):
        source = source.replace(f'func {method}(canvas: Node2D', f'func {method}(canvas: DriftProbe')
    Path('field_life_' + label.lower() + '.gd').write_text(source)
PY

"$GODOT" --headless --editor --import --quit > import.log 2>&1
if grep -E 'Parse Error|Compile Error|Failed to load script' import.log; then exit 1; fi
"$GODOT" --headless --script res://witness.gd 2>&1 | tee witness.log
if grep -E 'SCRIPT ERROR|ERROR:|MISMATCH' witness.log; then exit 1; fi
