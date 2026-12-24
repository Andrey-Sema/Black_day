"""Pack the next two ranged roles without modifying first-wave recipes."""
from pathlib import Path
import sys
HERE=Path(__file__).resolve().parent
sys.path[:0]=[str(HERE), str(HERE.parents[1]/"src")]
import pack_ranged as packer
packer.NAMES=("arquebusier","slinger")
packer.main()
