# Bridge and Bells east/west wall paint-over

Pale Bridge (shape 6) and The Bellfoundry (shape 7). At zero HP each runtime sheet retains
its original name and CastleArt.sheet_of logic, and uses the original castle Blender render
as a color/registration reference. North and south, tower-gate silhouettes on those sides,
and the joins at the four corners retain the exact released ruin RGBA. The script can also
generate light/heavy working plates.
Those plates are not published or used by the game in this patch: existing live wall art
can mask independent tower damage and needs separate mixed-stage review. This pass does not produce
tower-pair atlases, change grass or shadows, or touch simulation.

The packed sizes on the base commit c02b150 are 2560×1788 and 2560×1852 respectively (the
historical brief assumed four extra padding rows). Each sample keeps the keeps.json layout and
the 1.5 atlas density. Raster zero-HP craters use true alpha. The original full-health, fallen
tower, and court atlases remain untouched. Paint is constrained to the existing module visual
ownership rectangle; E/W consecutive breaks have no high continuous outgoing sill, because the
renderer cannot distinguish the first module of a chain from a single opening. Beneath the
original flanking towers the baked footing is retained; this is not new tower destruction art.

Reproduce (Python 3, Pillow, numpy):

    python tools/art/castles/bridge_bells/paint_damage.py --out=/tmp/bridge-bells --stage even --stage odd --stage all

If starting from an unapproved atlas, give --ruins-source the six originals from c02b150.
The six [67]_{even,odd,all}.webp files replace the existing images in assets/art/fortress/keeps/.
Exact RGBA WebP is used for the new cutaways, so re-encoding does not shift the color of
undamaged masonry. The damage pigment near each break follows its own sandstone or grey-green
stone palette. Artwork and source are owned by Black Day.

The visual comparison contains atlas projections on a fixed background at 0.65× and 1.05×:
not screenshots and not independent acceptance. pale_bridge and bellfoundry are the story
fixtures for the actual game. GL viewing at both zooms with adjacent stage mixtures and separate
gate/army overlap is still required before publication.

## Verification

Retain the original six ruin sheets from c02b150 in a separate folder for the visual comparison:

    python tools/art/castles/bridge_bells/review_damage.py --before=/tmp/original-keeps \
        --after=/tmp/bridge-bells --report=/tmp/bridge-bells-review

The accepted raster bounds and RGBA8 dimensions are unchanged. The three replacements keep an
uncompressed payload of 52.38 MiB for Bridge or 54.26 MiB for Bells (0 MiB delta); WebP on-disk
size is separate. This is a sizing calculation, not a GPU measurement. Tone across the footprint
of independently fallen towers in otherwise demolished wall ownership cannot be guaranteed
by these sheets alone; that requires examining the existing tower-overlay logic in-game.
