# W2 local costume stow follow-up: arquebusier and slinger

These are independent art-only candidates after the accepted W2 atlas
publication. The inert fictional character props already present in the
art are unchanged, including their mesh, pose and silhouette. This small
visual costume component connects the stowed prop to the character's
existing bandolier/stone bag on ladder poses. New cloth only; no actual
weapon operation or mechanism, no changes to gameplay, roster, native
libraries, prior PR assets or shared rig. Original material libraries
and authored art belong to Black Day.

The old and new saved Blender source poses can be compared by
`check_visual_stow.py`. All original animation slots are verified against
the corresponding frozen Blender model; old geometry/pose keys retained.
There are two axes × six ladder columns per appearance. New mesh is
visible only in the ladder row (folded/out of sight in unrelated poses).
The previous atlas must match the exact PNG hashes in
`old-atlas-receipts.json`. Canonical independent packer samples four
unrelated poses from the new source on each edited axis, and checks
every unedited old atlas cell for exact pixel equality. The archive
does not include superseded external raw renders or third-party art.

## Reproduction

Blender 4.3.2, Python 3, Pillow and NumPy.

```sh
./reproduce_stow.sh /path/to/frozen/W2/factions /path/to/output
```

Output is standalone corrected faction atlas subset, packed receipt JSON,
and new editable Blender files. Use the original frozen base PNGs,
not a later revision. The four source directories include the former
role/faction-specific render code plus the new visual-only
`visual_stow.py` hook. The source digest manifest describes the exact
input recipe files. No game-engine code is changed.
