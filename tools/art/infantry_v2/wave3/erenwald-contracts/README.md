# Black Day · Erenwald paid companies
Original, editable Blender 4.3.2 gallowglass and landsknecht rigs, including
physical model parts and named Actions. They represent mercenary equipment
contracts in the game, not a claim about a living nationality. The old asset
stand-ins were billman and greatsword. No external textures/meshes/photographs.

Run next to this README with Blender Cycles CPU and Python Pillow/NumPy:

    sha256sum -c source.sha256
    blender -b -t 2 --python-exit-code 2 -P erenwald/contracts/render_mercenaries.py -- --atlas --blend --spp 26 --super 2 --out rebuilt-frames
    python3 erenwald/pack_erenwald.py rebuilt-frames --out rebuilt-runtime --roles gallowglass,landsknecht --no-sheet
    python3 erenwald/validate_erenwald.py rebuilt-runtime --roles gallowglass,landsknecht --out rebuilt-validation.json
    blender -b -t 2 --python-exit-code 2 -P erenwald/contracts/contract_projection.py -- --out bounds.json
    blender -b -t 2 --python-exit-code 2 -P erenwald/contracts/contract_motion.py -- --out motion.json
    python3 erenwald/contracts/contract_preview.py rebuilt-frames --out rebuilt-review

Same common R4 anatomy and projection with two physical weapon grips.
Runtime sprites are 192×144 per cell with (64,121) support, seven full rows
plus strike 2, three directions and one material mask alongside each atlas.
Files here are not loaded by the game. Activation, rendering performance and
game checks belong to the integration task.
