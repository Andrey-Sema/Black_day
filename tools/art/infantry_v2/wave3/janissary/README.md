# Contract infantry: Janissary art source capsule

This cosmetic-only package combines the unchanged Erenwald R6 art with the
Sarven R7 ladder carry-tab correction. No gameplay file, behavior or faction
assignment is modified. All meshes, textures and materials are procedural
project originals.

- `factions/{erenwald,sarven}/`: 12 original paired color/mask PNGs per
  appearance; 144 sprite cells per appearance, logical cell 192 × 144.
- `editable/janissary/`: saved Blender 4.3.2 sources with 54 sampled timeline
  frames, action markers, props and materials. No external data dependencies.
- `sources/`: separate exact reproduction receipts and code for each variant.
- `qa/`: exact hashes, saved-scene placement, pixel delta and technical QA.
  Representative 0.49×/3× sheets are atlas previews, not in-game captures.

With Blender 4.3.2 on PATH and Python with Pillow and NumPy:

```sh
bash reproduce_contract_gunner.sh /tmp/black-day-janissary
# Or bake only the Sarven correction:
bash reproduce_contract_gunner.sh /tmp/black-day-janissary-sarven sarven
```

Full output atlases are deterministic repacks from renders. Blender raw PNGs
may contain different render timing metadata even when their pixels and image
chunks match. See `qa/keeper-r7-isolated-rebake.json` for sampled production
settings in an isolated source-only workspace and `qa/keeper-r7-exact-delta.json`
for decoded change coordinates. Leave the approved R6 Erenwald files intact.
