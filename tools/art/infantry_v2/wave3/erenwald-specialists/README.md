# Black Day · Erenwald military specialists and a mercenary
This is the portable Blender 4.3.2 source package for shield captain,
saboteur and routier. Blender Cycles CPU and Python Pillow/NumPy suffice.
No premade character, photograph, downloaded texture or image driver.
References are the game's own roster and narrative; routier was formerly a
militia stand-in. The identities are in uniforms and physical equipment,
not painted effects or a team-tint switch.

Commands from this directory:

    sha256sum -c source.sha256
    blender -b -t 2 --python-exit-code 2 -P erenwald/specialists/render_specialists.py -- --atlas --blend --spp 26 --super 2 --out rebuilt-frames
    python3 erenwald/pack_erenwald.py rebuilt-frames --out rebuilt-runtime --roles shield_captain,saboteur,routier --no-sheet
    python3 erenwald/validate_erenwald.py rebuilt-runtime --roles shield_captain,saboteur,routier --out rebuilt-validation.json
    blender -b -t 2 --python-exit-code 2 -P erenwald/specialists/specialist_projection.py -- --out bounds.json
    blender -b -t 2 --python-exit-code 2 -P erenwald/specialists/specialist_motion.py -- --out motion.json
    python3 erenwald/specialists/specialist_preview.py rebuilt-frames --out rebuilt-review

The common armature defines support and exact grip sockets. Game assets
remain 2D with seven primary rows and one alternate, three directions and
one material mask per image. Game/catalog activation and benchmarks are
separate. The sources are provided for modification rather than imported into
Godot. Do not describe contact renders in this folder as a game capture.
