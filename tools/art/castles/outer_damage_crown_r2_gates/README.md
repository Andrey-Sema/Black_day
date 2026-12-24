# Crown R2 / Raven Keep: four genuine gate cavities and supported ruins

This source namespace only covers the four independent E/W gate pairs of
castle 1. N/S geometry, wall/corner artwork, footing and new cut ownership
are produced by the separate Crown R2/R2b wall recipes. The game payload is
exactly the heavy wall PNG, existing unchanged 64 actor cells, new metadata
and independent wall underlay atlas. No terrain, shadows, `WALK_LIFT`, game
rules, native libraries, save format or version are changed. The old Crown
pair art and Star's directional asset contract remain independent.

## Rebuild using the repository source

Use Blender 4.3.2, Python 3 with Pillow, NumPy, SciPy and the DejaVu Sans
font. Use the **pristine canonical 7812122bd689c231a7589349309c3ca94cd2a6c6**
checkout for castle generation. Build `R1_WORK` with the original
[Crown wall and pair recipe](../outer_damage_crown/README.md), preserving its
`raw/{front9,front16,rear9,rear16}`, `crown_{even,odd,all}.json` and original
`crown_2.json` lowbank physical plan. The old per-gate render is the source
of the 64 accepted actor colours/depth caches and prior East colour plates.
Recover the exact previous published packed Crown gate inputs from immutable
PR #384 ancestor **d5dde500c04a3847424fb162eca4fe2dcd2735f8**, not a current
modified export directory:

```sh
mkdir -p "$IMMUTABLE_R1_GATES"
for f in castle_1_gate_pairs.json castle_1_gate_pairs.png castle_1_gate_pairs_underlay.png; do
  git -C "$REPO" show "d5dde500:assets/art/damage/keeps/$f" >"$IMMUTABLE_R1_GATES/$f"
done
```

Old packed `json/png/underlay` are independently pinned in
`crown_gate_dependency_pins.json`. Generate R2 wall plan/source/support L8
with [Crown R2 wall recipe](../outer_damage_crown_r2/README.md), then
`R2B_EXPORT` with the [R2b N/S and physical support cut recipe](../outer_damage_crown_r2b/README.md).
Its 5 source textures and 3 actual cutaway masks are pinned by
`final_crown_wall_inputs.json`. The grounded native support L8 in the R2
work folder has the combined actor/footing actual silhouette, not a painted
opaque rectangle; the full source-owner L8 has 120,725 owned pixels. Exact
`crown_west_bank.py` now supplies the canonical isolated flank plus real
attached ivy/footing in the **bank-only** selected geometry. The corrected
support ownership cut is 255 in actual destroyed modules; an old full wall
cannot hide this real support.

```sh
CANON="$REPO/tools/art/castles"
bash "$CANON/outer_damage_crown_r2_gates/rebuild_crown_r2_gate_packet.sh" \
    "$ORIGINAL" "$R1_WORK" "$IMMUTABLE_R1_GATES" "$R2_WORK" "$R2B_EXPORT" \
    "$WORK/crown-r2-gates"
```

The driver writes only the explicitly named work folder. It checks the
canonical renderer/dependency SHA, original R1 gate hashes, accepted raw
actor/geometry/depth and East masks, R2 source plans and new bank helpers,
and all pinned R2b atlas/cut SHA. The existing `gate_pair_actors.py`,
shared `outer_damage_star/gate_pair_ruin.py` and original Crown recipes are
linked into its work-only legacy source folder, rather than duplicated in
this packet. The included Crown generalized layer engine is the exact
version used for the physical passes.

It builds the original R2 light static layers, then four independent heavy
Blender scenes and three actual even/odd/all scenes. Heavy uses real full
deck+liner old/new four-subray depths *before* removing all old baseline
gate meshes, then only whole-object conservative culling: no partially
rewritten polygon, colour or geometry. Pre/post-cull hit masks match and
maximum actual depth delta was zero at all four gates. The full 150×171
crop covers the previously missed inward part of the east gate. Each actual
zero scene supplies the exact new grounded West bank and original lowbank
geometry; there are twelve complete physical zero sources. The renderer
never recreates accepted actor colours during these passes.

With the actual generated R2 raw caches already present, `PACK_ONLY=1`
executes the same exact source preflight, heavy projection, ray checks,
east colour proof, deterministic golden/candidate/repeat pack, support and
mixed-case checks without calling Blender. This portable layout and offline
path were tested on actual retained Blender output. The output is
`WORK/crown-r2-gates/gate-full-final/` (three gate files and the heavy PNG,
verified against `production.sha256`). Repeated packing with identical raw
inputs is byte-identical. We do not promise independent Cycles rerenders
on different hardware produce bit-identical colour bytes; the checks pin
the accepted raw inputs and stop at discrepancy instead of silently changing
approved art.

## Evidence and exact color-source policy

* 14,137 E/W native heavy RGB changes backed by actual visible geometry;
  four stone cavities with 1,124/927/1,120/684 exposed liner cells in their
  own HP bands. The original alpha and protected gate-owner RGBA remain
  exact. Zero overlap with 4,891 actual N/S selected source texels.
* Four exact raw 1-pixel shadow samples were not transferred to the new
  colour projection (rear9 x121,y125; rear16 x46,y96; x72,y97; x45,y123).
  The independent actual ray/depth evidence, measured RGBA and native
  interpolation footprints are in `docs/art/outer_damage/crown-r2-gate-physical-scope.json`.
  All twelve touched native interpolation samples preserve their prior exact
  source RGBA. No geometry/depth smoothing, fake pixel painting, alpha
  deletion or near-black native RGB introduced. The strict raw source SHA
  and four coordinate witnesses must match exactly before that bounded
  source correction is used.
* All twelve previous East wall/bank colour files were retained only after
  actual new per-subray re-derivation, exact original canonical source/cut,
  exact hide/old/cut aggregate comparison and **zero** physical alpha
  differences. The previously accepted RGB remains untouched; actual new
  raw planes and rays are separately retained as provenance. West uses only
  actual new colour. Full receipts in `crown-r2-exact-east-colour-selection.json`.
* 3,407,040 heavy and 10,221,120 zero visibility cells re-derived exact.
  20,735 physically unsupported inherited zero pixels removed only when
  selected ray, actual material/alpha, stock and true grounded support are
  absent. Original R1 strong unbacked pixels 19,886 → 0 in the complete
  fully-cut source audit. 54,905 true West support texels retained, zero
  lost or missing real bank/selected rays; stronger mask 54,748/54,748.
* 240 mixed-source cases reviewed, 28 generic disconnected component
  screening flags (not automatic proof of floating ground stones), zero
  long unsupported rows at the actual adjacent-ruin boundary. Crown does
  not need Star's directional-end metadata opt-in.
* Upper additional RGBA8 memory estimate per current Crown 40.655 MiB;
  this is not a runtime GPU measurement. Only the current castle's layers
  are loaded by the existing game renderer.

Two focused review sheets `docs/art/outer_damage/crown-r2-final-gates-0.65.png`
and `...-1.05.png` show physical heavy before/after and actual composed
R1/R2 both-ruined gate pairs. They are **offline source projections, not GL
game screenshots**. Real in-engine visual acceptance must be done on the
actual paused Raven Keep fixture; no claim of completed player acceptance.
