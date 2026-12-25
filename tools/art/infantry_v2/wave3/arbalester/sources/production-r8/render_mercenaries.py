"""Original mercenary body/prop factory using the shared offline sprite rig."""
import sys
from pathlib import Path

HERE=Path(__file__).resolve().parent
RANGED=HERE.parents[1]
sys.path[:0]=[str(HERE),str(RANGED/'src'),str(RANGED.parent/'rig')]
import render_ranged as renderer
from mercenary_models import build

renderer.KINDS=('longbowman','arbalester')
renderer.build=build
renderer.run()
