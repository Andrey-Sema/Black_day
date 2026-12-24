# Star independent gate production (R4)

First generate the exact original R2 and R3 wall inputs following [the wall recipe](../outer_damage_star_walls/README.md). Use the original canonical `7812122` archive, not the modified current ruin textures. Then call from the repository root with the variables made by that recipe:

```bash
bash tools/art/castles/outer_damage_star/rebuild_star_gate_packet.sh "$ORIGINAL" "$R2" "$R3" "$WORK/gates-r4"
```

This sequentially renders the six physical wall sources and the 64 actor colors (Blender 4.3.2, 10 samples, two threads; no OpenImageDenoise), locally opens the rear16 heavy cavity and repacks it. Pillow, NumPy, SciPy and the canonical castle source are needed. The final `production/` includes 3 gate files and corrected heavy atlas; compare `production.sha256`. The three old rupture WebP and three cutaway masks remain unchanged. The R2 gate plans, R3 wall plates and exact L8 ownership mask are generated or included by the wall recipe. None of the heavy generated plan dumps/raw PNG/NPZ files belong in game assets. The original physical Blender run is verified; offline packing is byte-reproducible, not a claim of byte identity of independent Blender rerenders on another system.

The cleanup is deliberately restricted to Star and requires the known stock-owner input. It never applies to a live plate or a physically supported wall/bank. The rear16 correction changes only the one approved envelope; it does not alter healthy gates, doors, iron or passage. Actual GL battle frames are not verified here. See `docs/art/STRUCTURE_DAMAGE.md` and recorded QA.
