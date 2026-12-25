"""Pack Mercenary atlases without altering the pinned ranged source capsule."""
import sys
from pathlib import Path

RANGED=Path(__file__).resolve().parents[2]
sys.path[:0]=[str(Path(__file__).resolve().parent),str(RANGED/'src')]
import pack_ranged as packer

packer.NAMES=('longbowman','arbalester')
packer.main()
