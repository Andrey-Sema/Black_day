"""Bake the actual contract-gunner model, independent of the regular arquebusier."""
from pathlib import Path
import sys

HERE=Path(__file__).resolve().parent
BASE=HERE.parents[1]
sys.path[:0]=[str(HERE),str(BASE/'src'),str(BASE/'next'/'src'),str(BASE.parent/'rig')]
import render_ranged as renderer
from contract_gunner import build
renderer.KINDS=('janissary',)
renderer.build=build
renderer.run()
