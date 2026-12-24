#!/usr/bin/env bash
set -euo pipefail
# GODOT=/path/to/Godot-4.7.2 USE_XVFB=1 bash capture_review.sh PROJECT SHOT OUT [star|crown]
P=$(realpath "${1:?project checkout}")
SHOT=$(realpath "${2:?final outer_damage_shot.gd}")
OUT=$(realpath -m "${3:?separate base/candidate output directory}")
GODOT=${GODOT:-godot}
case $("$GODOT" --version) in 4.7.2.*) ;; *) echo 'Use Godot 4.7.2' >&2; exit 2;; esac
[[ ! -e "$OUT/provenance.txt" ]] || { echo 'Use a fresh output directory' >&2; exit 2; }
PROFILE=$(mktemp -d)
trap '[[ -n "$PROFILE" && -d "$PROFILE" ]] && rm -rf -- "$PROFILE"' EXIT
export XDG_DATA_HOME="$PROFILE/data" XDG_CONFIG_HOME="$PROFILE/config" XDG_CACHE_HOME="$PROFILE/cache"
mkdir -p "$OUT" "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME"
run=()
if [[ ${USE_XVFB:-0} == 1 ]]; then run=(xvfb-run -a -s '-screen 0 1920x1080x24'); fi
{ git -C "$P" rev-parse HEAD; git -C "$P" status --short; sha256sum "$SHOT"; "$GODOT" --version; } > "$OUT/provenance.txt"
"$GODOT" --headless --path "$P" --import > "$OUT/import.log" 2>&1
if grep -E 'SCRIPT ERROR|Parse Error|Compile Error' "$OUT/import.log"; then exit 1; fi
capture() {
  local tag=$1 side=$2
  shift 2
  local dir="$OUT/$story/$tag/z$zoom"
  mkdir -p "$dir"
  "${run[@]}" "$GODOT" --path "$P" --rendering-method gl_compatibility --rendering-driver opengl3 \
    --audio-driver Dummy --resolution 1600x900 --fixed-fps 60 -s "$SHOT" -- \
    --story="$story" --expect-castle="$castle" --side="$side" --zoom="$zoom" --out="$dir" "$@" \
    2>&1 | tee "$dir/run.log"
  for stage in intact light heavy breach mixed repaired; do test -s "$dir/$side-$stage.png"; done
}
for zoom in 0.65 1.05; do
  case ${4:-star} in
    star)
      story=salt_road; castle=2
      capture east-wall-k13 east --wall-only --module-place=13 --double-breach
      capture west-bastion-k13 west --wall-only --module-place=13 --double-breach
      capture east-gate-k16 east --gate-number=2
      capture west-gate-k16-stress west --gate-number=2 --mixed-adjacent=-1 --mixed-stress
      capture north-gate-k12 north --module-place=12
      capture north-next-tower-k13 north --wall-only --module-place=13
      capture south-tonal-control-k13 south --wall-only --module-place=13
      ;;
    crown)
      story=raven_keep; castle=1
      capture east-wall-k13-double east --wall-only --module-place=13 --double-breach
      capture east-wall-k8-near-gate east --wall-only --module-place=8
      capture west-bastion-k13-double west --wall-only --module-place=13 --double-breach
      capture west-wall-k20-wide-curve west --wall-only --module-place=20
      capture north-visible-k13 north --wall-only --module-place=13
      capture south-visible-k11 south --wall-only --module-place=11
      for side in east west; do
        for gate in 1 2; do
          capture "$side-gate-$gate-heavy-adjacent" "$side" --gate-number="$gate" --mixed-adjacent=-1 --mixed-stress
          capture "$side-gate-$gate-paired-ruins" "$side" --gate-number="$gate" --mixed-adjacent=-1 --mixed-stress --paired-ruins
        done
      done
      ;;
    *) echo 'Choose star or crown' >&2; exit 2;;
  esac
done
