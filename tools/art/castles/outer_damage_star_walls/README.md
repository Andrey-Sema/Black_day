# Outer walls: Star R2/R3 production recipes and follow-up geometry

This directory is an independent **wall** production namespace. It combines the generalized castle 2–7 geometric plans with the tested Star R2 and R3 refinements. Use the already existing canonical `tools/art/castles/plan.py` and `bake.py` from the 0.37 parent **7812122bd689c231a7589349309c3ca94cd2a6c6**. Do not modify, import over, or regenerate Crown in this directory. Paired gate source and the final R4 localized repair are maintained separately in `../outer_damage_star/`; that directory's renderer helpers are not interchangeable with these wall versions.

## What is reproduced

- R2: original castle material/geometry, nested light/heavy, physical expanded north/south ruin slabs; two live stages, two gate-detail stages, corner separation, bank rubble, then three original even/odd/all variants. The packing refinements remove stray thin seam needles and expose eastern/western passages without replacing unrelated texture islands. R2 produces `walls-r2/export/{castle_2_light.png,castle_2_heavy.png,2_even.webp,2_odd.webp,2_all.webp}` and `walls-r2/cutaway_{even,odd,all}.png`. Use these **R2** plans, masks and textures as input to the separate gate actor/depth renderer.
- R3: two new physical live passes. The heavier visible E/W floor is a genuine raked excavation within its projected owner, not a marker line or tint; N/S sites prefer an exposed lip. Six dozen secondary cuts treat the opposite lip where ownership and visibility permit. 160 physical cut sites cover the same 94 gameplay-owned modules per stage. The packer keeps all four entire paired-gate rectangles and three R2 rupture WebPs exact, as well as the actual L8 owner/corner masks. The final wall R3 live textures are in `walls-r3/export/`.
- R4: the gate-only rear16 heavy cavity correction, gate actor layers and floating fragments cleanup are another production step in the gate namespace. That final assembled heavy image is **not** the R3 heavy SHA listed here; don't regenerate it from R3 alone or use R3 heavy as if it were the final R4 asset. No Crown files, gameplay code, data, saves or native binaries are produced here.

Only the Star wall texture production and packing were rendered and verified in this recipe family. Castles 3–7 have distinct prefabricated geometry profiles, not completed artwork. Their original owner rasters must be supplied, and each must be rendered, visually reviewed and integrated independently.

### Architectural profiling (source, not rendered acceptance of other castles)

| Castle | Distinct material/fracture | Logical size | Extra wall RGBA8 MiB (no mipmaps) |
|---|---|---:|---:|
| 2 Star | Reddish brick and earthen bastions; stepped courses, pale fractured lime | 2560×1824 | 35.625 |
| 3 Wards | Granite; large blocks, abrupt quoin fractures, asymmetric steps | 2560×1852 | 36.172 |
| 4 River | Chalk; eroded diagonal cut and pale chips, curved moats | 2560×1692 | 33.047 |
| 5 Forge | Dense dark flake on octagonal teeth, lighter exposed core | 2560×1628 | 31.797 |
| 6 Bridge | Sandstone; offset squared course failures, bridgehead | 2560×1792 | 35 |
| 7 Bells | Green-grey curved wedge, irregular fragments, copper roofs | 2560×1856 | 36.25 |

All follow their authored 54-cell registration at density 1.5, use actual physical cross-sections and preserve module ownership. Actual VRAM, GPU frames, clipping, clicks and repair require a separate integrated-game test.

## Exact Star reproduction

Run from the root of a checkout containing this directory and the original commit. Linux paths below are examples defined by the caller, never local-machine scratch paths in the recipes. The recorded baseline was Blender 4.3.2, Python 3.12.16, NumPy 2.5.5, Pillow 13.0.0, Shapely 2.1.2 / GEOS 3.13.1; the review PNGs use DejaVu Sans. The physical render uses CPU, density 1.5, 12 samples, three threads and no OpenImageDenoise (the original installation lacked it). Keep the heavy Blender processes serial. Python needs Pillow, NumPy, Shapely. Reproduction of the packed bytes is verified with the recorded raw images; a different Blender/GEOS/Pillow build can change generated pixels and must not be claimed to have verified the original hashes.

### 1. Obtain original art and canonical renderer, not overwritten ruined sheets

```bash
set -euo pipefail
ROOT="$(git rev-parse --show-toplevel)"
WALL="$ROOT/tools/art/castles/outer_damage_star_walls"
BASE=7812122bd689c231a7589349309c3ca94cd2a6c6
WORK="$(mktemp -d)"
ORIGINAL="$WORK/original"
R2="$WORK/walls-r2"
R3="$WORK/walls-r3"
mkdir -p "$ORIGINAL" "$R2" "$R3"

# Extract only source files; no extra checkout and no writes to the main working tree.
git -C "$ROOT" archive "$BASE" tools/art data/siege.json \
  assets/art/fortress/keeps/keeps.json \
  assets/art/fortress/keeps/2_intact.webp \
  assets/art/fortress/keeps/2_even.webp \
  assets/art/fortress/keeps/2_odd.webp \
  assets/art/fortress/keeps/2_all.webp | tar -xf - -C "$ORIGINAL"

CANON="$ORIGINAL/tools/art/castles"
SOURCE="$ORIGINAL/assets/art/fortress/keeps"
OWNER="$WALL/ownership/castle_2_gate_owned.png"
export PYTHONDONTWRITEBYTECODE=1 OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1

python3 "$WALL/verify_star_source.py" --canonical-root "$ORIGINAL"
python3 "$WALL/check_outer_geometry.py" --castle 2 --source "$SOURCE" \
  --owners "$WALL/ownership" --recipes "$CANON"
```

The included small L8 original ownership mask is the exact conservative Star input (115,097 native nonzero pixels) used by the actual R2/R3 wall production. Do not substitute a newly derived gate silhouette after review.

### 2. Produce the original R2 wall input and all gate cutaway surfaces

The driver is non-rendering by default: omit `--render` to print every command, or use `--plans` to generate only the five deterministic geometry JSON files.

```bash
python3 "$WALL/outer_damage_followup.py" 2 --recipes "$CANON" \
  --source "$SOURCE" --work "$R2" --gate-owner "$OWNER" \
  --threads 3 --samples 12 --render
python3 "$WALL/verify_star_source.py" --canonical-root "$ORIGINAL" --r2 "$R2"
python3 "$WALL/outer_star_review.py" "$SOURCE" "$R2"
```

This driver uses the portable rupture wrapper `outer_ruin_render.py`, preserving canonical projection/color/lighting while disabling the unavailable denoiser. It emits the nine raw PNG passes, five packed images, three reveal masks and quantitative QA. Inspect `$R2/star-qa.json` and `$R2/star-stage-proof.png`; the latter is a texture projection, not a game capture.

### 3. Build the two R3 physical live stages

```bash
python3 "$WALL/outer_star_r3_plan.py" --recipes "$CANON" \
  --source "$SOURCE" --work "$R3"
python3 "$WALL/verify_star_source.py" --canonical-root "$ORIGINAL" --r2 "$R2" --r3 "$R3"

for grade in 1 2; do
  blender -b -t 3 --python-exit-code 1 -P "$WALL/outer_star_r3_render.py" -- \
    --source="$CANON/bake.py" --plan="$R3/star_${grade}.json" --density=1.5 \
    --samples=12 --out="$R3/live_${grade}.png" --grade="$grade"
done

python3 "$WALL/outer_star_r3_pack.py" --recipes "$CANON" \
  --source "$SOURCE" --work "$R3" --previous "$R2/export" \
  --gate-owned "$OWNER" --corner-only "$R2/corner_only.png"

python3 "$WALL/outer_star_r3_qa.py" "$SOURCE" "$R3" "$R3/export" "$OWNER" \
  --castle 2 --recipes "$CANON"
python3 "$WALL/outer_star_r3_review.py" "$SOURCE" "$R3" "$R2/export"
python3 "$WALL/outer_star_r3_cumulative.py" "$SOURCE" "$R2/export" \
  "$R3/export" "$R3/cumulative-surface-proof.json"
python3 "$WALL/verify_star_source.py" --canonical-root "$ORIGINAL" \
  --r2 "$R2" --r3 "$R3" --packed
```

R3 packing reuses the original R2 gate arch details, corner separation and immutable rupture sources. It opens new silhouettes while preserving prior holes. 5/5 packed images and 3/3 R2 reveal masks matched on repeat packing. The manifests record baseline, original mask, JSON plan, raw RGB/alpha renders and packed SHA256; the seven JSON plan dumps and raw PNGs are generated locally, not shipped.

### 4. Hand-off and integration

- Keep R2 directory intact for the independent gate-pair actor/depth source. Its three reveal masks, three rupture WebPs and the existing R2 plans are inputs to that pipeline; they are **not** replaced by R3 plans. Use the R3 two live packed textures as the actual wall output.
- Coordinate final R4 with the gate recipe's local rear16 correction and independent tower cells. Use that gate pipeline's final heavy and paired-gate assets after its checks. R2/R3 doesn't modify any of those files automatically.
- Transfer only verified textures to their existing logical asset paths: `castle_2_light.png`, final assembled `castle_2_heavy.png` in `assets/art/damage/walls/`; `2_even.webp`, `2_odd.webp`, `2_all.webp` in `assets/art/fortress/keeps/`. Generate/keep matching Godot imports; do not overwrite the intact atlas. Confirm asset provenance in CREDITS. Run Godot 4.7.2 headless import and focused structural tests; complete true game-frame acceptance separately (0.65×, 1.05×, each side, mixed states, repair).
- The separate original Crown recipe stays at `../outer_damage_crown/`. Do not replace its scripts, assets, output or quality evidence with this generalized package.
