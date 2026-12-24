"""Same offline atlas and proof renderer, isolated next infantry types."""
from pathlib import Path
import sys
ROOT=Path(__file__).resolve().parents[2]
sys.path[:0]=[str(Path(__file__).resolve().parent),str(ROOT/"src"),str(ROOT.parent/"rig")]
import render_ranged as renderer
from wave2_ranged import build
renderer.KINDS=("arquebusier","slinger")
renderer.build=build
renderer.run()
