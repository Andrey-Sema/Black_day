# Infantry v2 — editable art production

The runtime is still 2D and batched. Each authored appearance uses a common articulated Blender rig with separate pelvis, thighs, shins, feet, arms, hands and weapon sockets. The four isolated source capsules keep exact recipes for approved revisions. Do not replace their inputs with a newer experimental rig.

- source/erenwald/README.md: five Erenwald melee types, editable scenes and bake.
- source/sarven/sarven-melee/README.md: five Union melee types and reproduction.
- source/ranged/reproduce_capsule.sh: archer, crossbowman, pavise for either side.
- source/elite/: halberdier and greatsword for both sides.

These are original procedural Blender 4.3.2 materials; no third-party textures or meshes were incorporated. Use Blender 4.3.2 and the Python/Pillow versions noted by the capsules for exact raster reproduction. Run the capsule's own source hashes, then compare runtime PNGs against the final receipt before replacing anything. The parent .gdignore keeps these offline sources out of game imports/exports.

Generate crop manifests after changing atlases: `python tools/art/infantry_v2/build_crops.py assets/art/units/army/factions`. The crop preserves every nonzero alpha pixel, the logical pivot and both facing signs of the shader's procedural infantry shadow. Source atlases retain 192×144 logical cells; the renderer packs reduced regions without resizing pixels.
