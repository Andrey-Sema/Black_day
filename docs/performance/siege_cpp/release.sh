#!/bin/bash
set -eu
# Run from d1213fc5 after import. First argument is a fresh lab location outside the checkout.
root=$(realpath "$1")
mkdir "$root"
mkdir "$root"/{game,run,home}
export HOME="$root/home"
cp -a src bin data scenes default_bus_layout.tres export_presets.cfg icon.svg icon.svg.import project.godot "$root/game/"
cp -as "$PWD/assets" "$root/game/"
mkdir "$root/game/.godot"
cp -as "$PWD/.godot/imported" "$root/game/.godot/"
cp -a .godot/editor "$root/game/.godot/"
cp bin/libblackday.linux.template_release.x86_64.so "$root/run/"
ln "$2" "$root/run/battle.x86_64" || cp "$2" "$root/run/battle.x86_64"
python - "$root/game" <<'PY'
from pathlib import Path
import sys
d=Path(sys.argv[1])
p=d/'project.godot'
s=p.read_text().replace('run/main_scene="res://scenes/sandbox/battle_sandbox.tscn"','run/main_scene="res://Assault.tscn"')
assert 'res://Assault.tscn' in s
p.write_text(s)
(d/'Assault.tscn').write_text('''[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://Assault.gd" id="1"]

[node name="Assault" type="Node"]
script = ExtResource("1")
''')
s=Path('tools/profile_story_assault.gd').read_text().replace('extends SceneTree','extends Node',1).replace('quit(', 'get_tree().quit(')
s=s.replace('func _initialize() -> void:', '''func _ready() -> void:
	print("ENV ", Engine.get_version_info()["string"], " debug=", OS.is_debug_build(), " native=", NativeBridge.available(), " template=", OS.has_feature("template"))
	if OS.is_debug_build() or not NativeBridge.available() or not OS.has_feature("template"):
		get_tree().quit(8)
		return''')
(d/'Assault.gd').write_text(s)
PY
cd "$root"
godot --headless --path game --import >import.log 2>&1
godot --headless --path game --export-pack Linux "$root/run/battle.pck" >export.log 2>&1
test -s run/battle.pck
./run/battle.x86_64 --headless --quit-after 8 -- --units=1200 --works=18 --warmup=36 --ticks=140 --repeats=3 >stress.log 2>&1
./run/battle.x86_64 --headless --quit-after 8 -- --units=0 --warmup=980 --ticks=180 --repeats=3 >stock.log 2>&1
grep -c ASSAULT_PERF stress.log stock.log
