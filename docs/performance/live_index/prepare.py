from pathlib import Path
import shutil, subprocess

# a = untouched pinned checkout, c = throwaway source tree without .git.
base = "b8fc6c9edd6bfb909c3e715d8a78f41edfce071b"
pinned = "c83a65144f01ad65b4fbbca76f1a4108d2fca1f2"
def sha(folder):
    return subprocess.check_output(["git","-C",folder,"rev-parse","HEAD"],text=True).strip()
if sha("a") != base or sha("a/native/godot-cpp") != pinned:
    raise SystemExit("Wrong checkout or submodule")
if subprocess.check_output(["git","-C","a","status","--porcelain"]):
    raise SystemExit("Use a clean checkout")
if Path("lab").exists() or Path("c").exists():
    raise SystemExit("Use a fresh folder")
Path('results').mkdir(exist_ok=True)
Path('c').mkdir()
for item in ('assets','bin','src','native','tools','data','scenes'):
    shutil.copytree(Path("a")/item,Path("c")/item,ignore=shutil.ignore_patterns(".git"))
for item in ('default_bus_layout.tres','export_presets.cfg','icon.svg','icon.svg.import','project.godot'):
    shutil.copyfile(Path("a")/item,Path("c")/item)
shutil.copyfile("target_separation.cpp.txt","c/native/src/target_separation.cpp")
h=Path("c/native/src/native_targets.h")
s=Path("a/native/src/native_targets.h").read_text()
start="\tbool configure_soldiers("
s=s.replace(start,"\tgodot::PackedVector2Array read_pushes(const godot::PackedInt64Array &ids,\n\t\t\tconst godot::PackedByteArray &status, double max_radius, double tolerance, int64_t limit) const;\n"+start)
h.write_text(s)
p=Path("c/native/src/native_targets.cpp")
s=Path("a/native/src/native_targets.cpp").read_text()
start="void NativeTargets::_bind_methods() {"
s=s.replace(start,start+"""
	ClassDB::bind_method(D_METHOD("read_pushes", "ids", "status", "max_radius", "tolerance", "limit"),
			&NativeTargets::read_pushes);""")
p.write_text(s)
for path,bef,aft in [('target_mirror.gd','var searches: bool = false','var test_keep := false\nvar searches: bool = false'),('soldier_batch.gd','if mirror != null and not mirror.searches:', 'if mirror != null and not mirror.searches and not mirror.test_keep:')]:
    s=Path('a/src/sim/'+path).read_text()
    assert s.count(bef)==1
    Path('c/src/sim/'+path).write_text(s.replace(bef,aft))
