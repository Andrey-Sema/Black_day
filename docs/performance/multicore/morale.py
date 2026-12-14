"""Experimental spatial locality in morale. Use on the isolated lab after engine.py."""
from pathlib import Path
p=Path("lab/src/sim/ai/battle_morale.gd")
s=p.read_text().replace("var escaped:", "static var use_grid := false\nvar nearby: Array[SimSquad] = []\n\nvar escaped:")
old="\tfor other in world.squads:\n\t\tvar offset := other.anchor - squad.anchor"
assert s.count(old)==1
s=s.replace(old,'''	var candidates: Array[SimSquad] = world.squads
	if use_grid:
		nearby.clear()
		# Pad the broad phase. The exact distance check below remains authoritative.
		world.squad_grid.query(squad.anchor, maxf(rules.support_range, rules.drum_range) + 1.0, nearby)
		candidates = nearby
	for other in candidates:
		var offset := other.anchor - squad.anchor''')
p.write_text(s)
p=Path("lab/tools/profile_performance_matrix.gd")
s=p.read_text().replace('"p4","p6"]','"p4","p6","grid"]')
s=s.replace('\t\t\t\t_mode = mode','\t\t\t\t_mode = mode\n\t\t\t\tBattleMorale.use_grid = mode == "grid"')
p.write_text(s)
