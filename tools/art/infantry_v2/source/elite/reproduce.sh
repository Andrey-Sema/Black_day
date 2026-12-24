#!/usr/bin/env bash
# Blender 4.3.2 and Python 3 + Pillow + NumPy. No downloaded art or add-ons.
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
blender=${BLENDER:-blender}
python=${PYTHON:-python3}
if [ "${1:-}" = "--list" ]; then
    cat "$here/manifest.tsv"
    exit
fi
goal=("${1:-all}" "${2:-all}")
output=${3:-"$PWD/elite-regenerated"}
case "${goal[0]}" in erenwald|sarven|all) ;; *) echo 'Faction: erenwald, sarven or all.' >&2; exit 2;; esac
case "${goal[1]}" in halberdier|greatsword|all) ;; *) echo 'Role: halberdier, greatsword or all.' >&2; exit 2;; esac
mkdir -p -- "$output"
output=$(cd -- "$output" && pwd -P)
scratch=$(mktemp -d "${TMPDIR:-/tmp}/black-day-infantry.XXXXXX")
cleanup() { rm -rf -- "$scratch"; }
trap cleanup EXIT
if [ -f "$here/sources.sha256" ]; then
    (cd "$here" && sha256sum --check --quiet sources.sha256)
fi
while IFS=$'\t' read -r faction role cut; do
    [ "${goal[0]}" = all ] || [ "${goal[0]}" = "$faction" ] || continue
    [ "${goal[1]}" = all ] || [ "${goal[1]}" = "$role" ] || continue
    clean="$scratch/frames/$faction-$role"
    script="$here/recipes/$cut"
    echo "Baking $faction / $role ($cut)"
    "$blender" -b -t 2 --python-exit-code 1 --python "$script/preview_elites.py" -- \
        --faction "$faction" --role "$role" --quality production --scene --full --out "$scratch/frames"
    "$python" "$script/pack_elite.py" "$clean" --out "$output"
    "$python" "$here/checks/verify_packed_elite.py" "$output" "$faction" "$role" --strict-dye
    if [ -f "$here/qa/$faction-$role.png.sha256" ]; then
        (cd "$output" && sha256sum -c "$here/qa/$faction-$role.png.sha256")
    fi
    mkdir -p -- "$output/scenes/$faction"
    cp -- "$clean/$faction-$role.blend" "$output/scenes/$faction/unit_$role.blend"
done < "$here/manifest.tsv"
