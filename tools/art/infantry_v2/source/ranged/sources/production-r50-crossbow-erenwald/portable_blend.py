"""Normalize only the render output destination of a staged editable model."""
from hashlib import sha256
from pathlib import Path
import json
import sys
import bpy


def digest(p):
    return sha256(p.read_bytes()).hexdigest()


path=Path(sys.argv[sys.argv.index("--")+1]).resolve()
receipt=Path(sys.argv[sys.argv.index("--")+2]).resolve()
original=digest(path)
scene=bpy.context.scene
missing=[x.name for x in bpy.data.images if x.source in ("FILE","MOVIE","SEQUENCE") and not x.packed_file]
libraries=[x.name for x in bpy.data.libraries]
fonts=[x.name for x in bpy.data.fonts if x.filepath not in ("","<builtin>") and not x.packed_file]
if missing or libraries or fonts:
    raise RuntimeError(f"Unpacked dependencies: images={missing}, libs={libraries}, fonts={fonts}")
bpy.context.preferences.filepaths.save_version=0
scene.render.filepath="//renders/"
bpy.ops.wm.save_as_mainfile(filepath=str(path),compress=True)
receipt.parent.mkdir(parents=True,exist_ok=True)
receipt.write_text(json.dumps({
    "original_source_sha256":original,
    "source_sha256":digest(path),
    "portable_render_output":"//renders/",
    "unpacked_file_dependencies":[],
    "operation":"render output metadata only; animation/meshes/materials unchanged",
},indent=2)+"\n")
