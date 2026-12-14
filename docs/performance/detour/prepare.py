"""Construct external serial A/B laboratory from a clean base and only the PR's detour hunk."""
from pathlib import Path
import shutil

base = Path("a")
c = Path("c")
if c.exists() or Path("lab").exists():
    raise SystemExit("use an empty lab folder")
c.mkdir()
for name in ("src", "bin", "assets", "data", "tools", "scenes"):
    shutil.copytree(base / name, c / name)
for name in ("default_bus_layout.tres", "export_presets.cfg", "icon.svg", "icon.svg.import", "project.godot"):
    shutil.copy2(base / name, c / name)
source = c / "src/sim/siege/field_works.gd"
s = source.read_text()
a = s[s.index("func detour("):s.index("## A route around a rectangle")]
header = a[:a.index("\tvar nearest")]
b = Path("detour.gd.txt").read_text()
assert b.startswith(header)
dispatch = header + '''	if lab_code == "a":
		return _baseline(origin, destination, radius, danger, cut_through)
	return _candidate(origin, destination, radius, danger, cut_through)


'''
source.write_text(s.replace("const WALL :=", 'var lab_code := "a"\n\nconst WALL :=').replace(
    a, dispatch + a.replace("func detour", "func _baseline") + b.rstrip().replace("func detour", "func _candidate") + "\n\n\n"
))
shutil.copy2("probe.gd.txt", "candidate.gd")
for name in ("results", "release"):
    Path(name).mkdir(exist_ok=True)
