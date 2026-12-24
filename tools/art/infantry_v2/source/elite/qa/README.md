# Checks for the authored source files

4 appearances, 2 roles. Labels erenwald and sarven refer to the two
wardrobe variants, not to runtime battle mechanics. The JSON in this
folder records independent 144-pair checks per appearance. In total:
576/576 atlas-mask pairs and 48/48 Godot 4.7.2 PNG imports. The imports
were an asset-only headless project, not screenshots or full game CI.
Expected SHA-256 values refer to the exact packed PNGs. No runtime
or large-scale performance conclusion follows from these asset checks.

Relocation smoke: The bundle was copied to a different directory. Its
relative rig/recipe paths resolved, it generated an editable .blend,
and decoded RGBA pixels for idle, strike and hit (3/3 selected Erenwald
halberdier frames) matched the full existing bake exactly. Blender's
raw PNG export metadata contains render path, date and timing; those
fields are not present in the packed PNGs.

Cap revisions: Sarven R10 replaces the open shoulder/elbow seams of
R07/R08; the real padded overlap is modeled at each joint. Verify both
faction roles and judge the close view in the actual game.

Greatsword update R11 changes stance, gait, ready, late primary recovery,
hit recoil and the second attack. It preserves the entire climb/death
rows and regular contact frames 0–2 precisely. The changed pose rolls
the same physical blade plane with paired grip preserved, not a per-camera
model trick. In both variants 54 atlas/mask cells remain byte-identical
and 234 change. Representative unchanged attack and climb samples were
rendered again from the R11 cookbooks: 8/8 RGBA images/masks matched the
original pixels. Ready is an intentionally static hold; the packer uses
one canonical ready frame, and its motion pose is identical across the
six ready columns.
