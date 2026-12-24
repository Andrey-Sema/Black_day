# Crown: external curtain, not the court or the corner towers

These recipes accompany the art, not the simulator. The source geometry and
stone palette are the game's existing 1.5-density Blender castle by its
art team, authored in `tools/art/castles/{plan,bake}.py`. No third-party
sprite samples. All flights of dust and all moving gate leaves stay live.
The registration in keeps.json is read-only: never repack these sprites on
new shelves, even if a cut would save a few pixels.

## Repeat the pilot (Blender 4.3.2, Python 3.12, Shapely 2.1+, Pillow, NumPy)

Example shell, from the project root. Start with the unmodified fortress
assets at the parent commit of this art, rather than passing an already
processed directory as the source of `even`, `odd`, and `all`. For this pilot
the base main is 7812122bd689c231a7589349309c3ca94cd2a6c6 (0.37.0).
The source/control PNGs and JSONs in WORK are intermediates; they are not game assets.

```sh
T=tools/art/castles
R="$T/outer_damage_crown"
SOURCE=assets/art/fortress/keeps
WORK=/tmp/blackday-outer-crown
mkdir -p "$WORK" "$WORK/export"
for g in 1 2; do
  python3 "$R/outer_damage_plan.py" crown 1 "$g" "$WORK/crown_$g.json" --recipes "$T"
  blender -b -t 6 -P "$R/outer_damage_render.py" -- --source="$T/bake.py" \
    --plan="$WORK/crown_$g.json" --grade="$g" --density=1.5 --samples=12 --out="$WORK/live_$g.png"
  blender -b -t 4 -P "$R/outer_damage_gate_detail.py" -- --source="$T/bake.py" \
    --plan="$WORK/crown_$g.json" --grade="$g" --density=1.5 --samples=12 --out="$WORK/gate_detail_$g.png"
done
blender -b -t 3 -P "$R/outer_corner_mask.py" -- --source="$T/bake.py" \
  --plan="$WORK/crown_1.json" --density=1.5 --samples=4 --out="$WORK/corner_only.png"
blender -b -t 4 -P "$R/outer_breach_rubble.py" -- --source="$T/bake.py" \
  --plan="$WORK/crown_2.json" --density=1.5 --samples=10 --out="$WORK/low_banks.png"
python3 "$R/outer_damage_pack.py" 1 --source "$SOURCE" --work "$WORK" --output "$WORK/export" \
  --recipes "$T" --gate-owned "$R/ownership/castle_1_gate_owned.png"
python3 "$R/outer_damage_qa.py" "$SOURCE" "$WORK" "$WORK/export" "$R/ownership/castle_1_gate_owned.png"
```

The gate-ownership raster is derived from the union of tower overlay masks
of the sixteen dual-tower conditions in the already approved Crown art;
the packer can also build it from that original JSON/mask via
`--gate-json ... --gate-mask ...`. It is never a selecting rectangle.
Ruin-pack stabilization never pastes any intact tower pixels. The separate
L8 cutaway and low-bank render are available to the gate-pair compositor
so a healthy tower cannot cover a genuine break.

## What is checked

Both live states physically use the authored wall boundary, including
edge-on runs and short facets hidden by the old south-facing-face test.
Crown has 94 noncorner module slots: 24 east, 24 west, 23 north, 23 south.
The same seeded chip sits in light and heavy, heavy strictly contains the
earlier cut. Packed art has a logical size of 2560 × 1832 at density 1.5.
Closed, open and portcullis control art do not change. Rendered e/w gaps
remove an optically overlapping end face and leave low Blender rock piles,
not a continuous opaque mortar sill. Intact, drops in HP, adjacent broken
modules, and manual restoration are represented in the *asset* contact sheet.

A 0.55-world-pixel band at every gameplay seam is pixel-identical to the original in both stages, including the arch lip. The image-only audit tests physical E/W openings in 12 even + 12 odd + 24 all
bands on each side (96 checks), the gate-ownership lock, inherited silhouettes,
registration and hashes. It is not an in-engine test of drawing order, picking,
pathing, combat or camera zoom. The draft PR must report those separately.

Two additional RGBA8 images, with the original keep import profile and mipmaps
off, are 37,519,360 bytes / 35.78125 MiB uncompressed (excluding driver overhead).
The three ruin sheets replace existing sheets of the same size; they do not add
any new resident ruin textures. Gate-pair resources are additional and separate.

## Crown pair sources after wall validation

The pilot uses the exact per-gate original Blender ownership geometry; only its
two source dependencies are now checked in locally, not an external archive.
Keep the original source tree at its recorded parent SHA for rendering, not
the newly generated plates. Produce the four source groups in one workdir.

```sh
REPO="$(pwd)"
python3 "$T/plan.py" crown --out="$WORK/crown_intact.json"
for kind in even odd all; do
  python3 "$T/plan.py" crown --ruin="$kind" --out="$WORK/crown_$kind.json"
done
for stage in intact light heavy even odd all; do
  for gate in front9 front16 rear9 rear16; do
    case "$stage" in
      light) plan="$WORK/crown_1.json"; set -- ;;
      heavy) plan="$WORK/crown_2.json"; set -- ;;
      intact) plan="$WORK/crown_intact.json"; set -- ;;
      *) plan="$WORK/crown_$stage.json"; set -- "--carve=$WORK/cutaway_$stage.png" "--bank-plan=$WORK/crown_2.json" ;;
    esac
    samples=10
    [ "$stage/$gate" = intact/front9 ] && samples=6
    blender -b -P "$R/bake_gate_pair_layers.py" -- --repo="$REPO" --pilot="$WORK" \
      --state="$stage" --gate="$gate" --plan="$plan" --out="$WORK/raw/$gate" --samples="$samples" "$@"
  done
done
python3 "$T/pack_gate_pair_layers.py" --repo="$REPO" --pilot="$WORK" \
  --raw="$WORK/raw" --output="$WORK/export"
```

The pair pack requires SciPy in addition to NumPy and Pillow. It stores an
actor atlas, a wall-underlay atlas and lossless compressed depth-visibility
fields. In a full breach the visibility field may be entirely zero; the
authored cut is checked separately. No alpha is restored in cleared source
pixels. The output is imported by the game at the original 1.5 density.
