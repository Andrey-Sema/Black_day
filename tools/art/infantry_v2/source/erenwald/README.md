# Black Day · Erenwald melee infantry, wave 1
This source folder is not imported by Godot. It contains five editable packed
Blender scenes, the pinned shared R4 anatomy/runtime, original procedural shaders
and recipes. All paths below are relative to this folder. No Blender add-on,
downloaded picture, HDRI, environment map or studio resource is needed.

## Reproduce
Blender 4.3.2 with Cycles CPU and Python 3 with Pillow/NumPy are required.
Run these commands in the directory that contains this README:

    sha256sum -c source.sha256
    blender -b -t 2 --python-exit-code 2 -P erenwald/render_erenwald.py -- --roles swordsman,spearman,pikeman,rondashier,militia --atlas --blend --spp 26 --super 2 --out rebuilt-frames
    python3 erenwald/pack_erenwald.py rebuilt-frames --out rebuilt-runtime --no-sheet
    python3 erenwald/validate_erenwald.py rebuilt-runtime --out rebuilt-validation.json
    python3 erenwald/motion_erenwald.py rebuilt-frames --out rebuilt-review
    blender -b -t 2 --python-exit-code 2 -P erenwald/audit_motion.py -- --out rebuilt-motion.json

Optional contact sheets:

    python3 erenwald/contact_review.py rebuilt-frames/swordsman --out rebuilt-review/swordsman

The renderer fixes the projection, pivot, lights and noise seed. Raw Blender PNG
metadata may differ by run. One contact pose per direction has been rerendered
independently with identical beauty/mask pixels, and packaging strips incidental
raw PNG metadata. Do not treat this sample as a full rebake of every frame.
The final installed texture SHA256 values are in proof/runtime-textures.sha256.
From the game repository root, compare that manifest to the installed candidates.

## Revisions
The exact revision/model/receipt for each role is in proof/revisions.json.
The final models each retain detached editable Actions: idle, walk, ready,
attack, reload, climb, hit, death, and strike 2. Current render calls reproduce
the case-specific identity and sleeve/armor/weapon choices in the scene.
Hero palette, readable silver edges and two-handed grasp are authored offline.
6×7 motion atlas, optional 6×1 alternate, 192×144 cells, pivot (64,121).
Mask R is team fabric, G trim, B zero. Battle behavior remains unchanged.

The development output, final review sheets and packed textures are maintained
outside this source folder: the shipped art goes in the canonical assets path.
The source has *no* GL performance benchmark. Godot engine code and imports
are deliberately separate from this offline toolchain.
