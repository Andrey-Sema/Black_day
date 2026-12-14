#!/bin/bash
set -eu
mkdir -p results release
cp matrix.gd.txt matrix.gd
python3 make_candidate.py a c b
export XDG_DATA_HOME="$PWD/tempdata/export"
if test ! -d lab; then
  mkdir lab
  cp -a c/{assets,src,data,default_bus_layout.tres,export_presets.cfg,icon.svg,icon.svg.import,project.godot,scenes,bin,tools} lab/
  python3 - <<'PY'
from pathlib import Path
p=Path('lab/project.godot')
s=p.read_text()
assert s.count('run/main_scene="res://scenes/sandbox/battle_sandbox.tscn"')==1
p.write_text(s.replace('run/main_scene="res://scenes/sandbox/battle_sandbox.tscn"','run/main_scene="res://Morale.tscn"'))
Path('lab/Morale.tscn').write_text('''[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://Morale.gd" id="1"]

[node name="Morale" type="Node"]
script = ExtResource("1")
''')
PY
fi
cp c/tools/profile_performance_matrix.gd lab/Fixture.gd
cp c/src/sim/ai/battle_morale.gd lab/src/sim/ai/
cp c/src/sim/army/{leadership.gd,holy_orders.gd} lab/src/sim/army/
python3 - <<'PY'
from pathlib import Path
s=Path("candidate.gd").read_text().replace("extends SceneTree","extends Node",1).replace("res://tools/profile_performance_matrix.gd","res://Fixture.gd").replace("\tquit(","\tget_tree().quit(")
s=s.replace("func _initialize() -> void:",'''func _ready() -> void:
	print("RELEASE_PROBE ", Engine.get_version_info()["string"], " debug=", OS.is_debug_build(), " native=", NativeBridge.available(), " template=", OS.has_feature("template"))
	if OS.is_debug_build() or not NativeBridge.available() or not OS.has_feature("template"):
		get_tree().quit(8)
		return''')
Path("lab/Morale.gd").write_text(s)
PY
godot --headless --path lab --import >results/import.log 2>&1 || { tail -10 results/import.log;exit 1; }
godot --headless --path lab --export-pack Linux "$PWD/release/morale.pck" >results/export.log 2>&1 || { tail -10 results/export.log;exit 1; }
if grep -E 'SCRIPT ERROR|ERROR:|Parse Error:' results/{import,export}.log | head -10 | grep .;then exit 1;fi
cp c/bin/libblackday.linux.template_release.x86_64.so release/
sha256sum release/morale.x86_64 release/morale.pck release/*.so
