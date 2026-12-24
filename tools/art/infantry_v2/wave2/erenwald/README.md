# Black Day · Erenwald officers
The three editable models in this folder are original commissioned game art:
swordmaster, drill captain and war captain. Blender 4.3.2 with Cycles CPU
and Python 3 with Pillow/NumPy suffice; no online texture library, Blender
add-on, font, image or premade figure is required. No third-party materials
are redistributed. The meshes, armature, actual weapon grips, cloth and
wool, steel, geometry, and all render transforms remain editable.

## Rebuild from source
Run the commands here, next to this README:

    sha256sum -c source.sha256
    blender -b -t 2 --python-exit-code 2 -P erenwald/officers/render_officers.py -- --atlas --blend --spp 26 --super 2 --out rebuilt-frames
    python3 erenwald/pack_erenwald.py rebuilt-frames --out rebuilt-runtime --roles swordmaster,drill_captain,war_captain --no-sheet
    python3 erenwald/validate_erenwald.py rebuilt-runtime --roles swordmaster,drill_captain,war_captain --out rebuilt-validation.json
    blender -b -t 2 --python-exit-code 2 -P erenwald/officers/officer_pose_check.py -- --out rebuilt-bounds.json
    blender -b -t 2 --python-exit-code 2 -P erenwald/officers/officer_motion_check.py -- --out rebuilt-motion.json
    python3 erenwald/officers/officer_preview.py rebuilt-frames --out rebuilt-proof

All motion preserves the fixed right-hand carrier and original witness
position (64,121); seven primary rows, a separate row for the alternate,
three independent cameras. Models retain all editable motion Actions.
The exact reference candidates are recorded in proof/runtime-textures.sha256;
CPU and platform floating point differences may affect image bytes. These
are Blender offline simulations of animation, not graphics benchmarks or
proof of running the full game. Game import/renderer inclusion is separate.

One concrete reproducibility sample: the three swordmaster alternate-contact
frames were rebaked from this portable source with Blender 4.3.2, 26 samples
and 2× rendering. All six decoded buffers (beauty and masks for three views)
matched their final source frames exactly. This is not an assertion that every
frame was independently rebaked. The independent source checks read actual
bones from the delivered .blend Actions; the first two hit poses drop the
pelvis by 165/121.8 mm with the two feet planted.
