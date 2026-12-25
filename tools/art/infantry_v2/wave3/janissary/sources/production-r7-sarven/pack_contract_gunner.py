"""Pack the new independent janissary appearance from strict Blender output."""
from pathlib import Path
import sys

HERE=Path(__file__).resolve().parent
sys.path[:0]=[str(HERE),str(HERE.parents[1]/'src')]
import pack_ranged as sprites
sprites.NAMES=('janissary',)
sprites.main()
