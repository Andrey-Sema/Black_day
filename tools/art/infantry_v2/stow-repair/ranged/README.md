# W1 follow-up, physical placement of decorative climb carry gear

Scope: Erenwald and Sarven crossbowman and pavise, as separate candidate art
patch. Original accepted W1/W2 folders and W3 are untouched. No game code,
metadata contracts, animation timing, camera, simulation or ABI changes.

The source is pinned to the existing portable releases (pavise R48, E
crossbow R50, S crossbow R49) with an extra decorative carrier modeled in
Blender. Each model preserves its old armature, poses, original props,
materials and visible non-climbing poses. Existing rear harnesses and
prop-side handles were not replaced. Cosmetic links become visible only
on the six climbing source poses; saved shape keys contain the six actual
fitted forms and old poses all remain exact.

Input capsules and reproducibility: `sources/<original-revision>/` includes
the original baseline source checksum list, the changed source list,
`carry_keeper.py`, the modified `ranged_kit.py` and `render_ranged.py`,
and other original dependencies. `bake_followup.sh <isolated-output>`
rebuilds four appearances with strict Blender 4.3.2 settings, Python
Pillow/NumPy pack. Can pass `pavise` / `crossbowman` as second argument and
`erenwald` / `sarven` as optional third to limit the rebuild.

`qa/keeper-pilot-side.png` is an actual saved Blender pose inspection sheet,
not a runtime atlas view (side climbing rows are not used by the game). The
runtime candidate is only the paired front/back climb row change.
