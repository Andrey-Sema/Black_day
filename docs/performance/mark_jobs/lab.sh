#!/bin/bash
set -euo pipefail
root=$PWD
mkdir -p results
if test -e work || test -L work;then
  echo "Start in a fresh benchmark directory." >&2; exit 2
fi
work=$(mktemp -d)
printf '%s\n' "$work" > work
cd "$work"
export XDG_DATA_HOME="$PWD/tempdata"
if ! test -f lab/project.godot;then
  mkdir -p lab release
  cp -a "$root/a"/{src,tests,bin,tools,data,assets,icon.svg,icon.svg.import,project.godot,scenes,default_bus_layout.tres,gdlintrc,export_presets.cfg} lab/
  cp "$root/linux_release.x86_64" release/morale.x86_64
  chmod +x release/morale.x86_64
  cp lab/bin/libblackday.linux.template_release.x86_64.so release/
  cp lab/tools/profile_performance_matrix.gd lab/Fixture.gd
  python3 - <<'PY'
from pathlib import Path
p=Path("lab/project.godot")
s=p.read_text()
assert s.count('run/main_scene="res://scenes/sandbox/battle_sandbox.tscn"')==1
p.write_text(s.replace('run/main_scene="res://scenes/sandbox/battle_sandbox.tscn"','run/main_scene="res://PostJob.tscn"'))
Path('lab/PostJob.tscn').write_text('''[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://PostJob.gd" id="1"]

[node name="PostJob" type="Node"]
script = ExtResource("1")
''')
PY
fi
cp "$root/probe.gd.txt" lab/PostJob.gd
godot --headless --path lab --import > "$root/results/import.log" 2>&1 || { tail -15 "$root/results/import.log";exit 1; }
if grep -qE 'SCRIPT ERROR|ERROR:|Parse Error:' "$root/results/import.log";then tail -15 "$root/results/import.log";exit 1;fi
godot --headless --path lab --export-pack Linux "$PWD/release/morale.pck" > "$root/results/export.log" 2>&1 || { tail -15 "$root/results/export.log";exit 1; }
if grep -qE 'SCRIPT ERROR|ERROR:|Parse Error:' "$root/results/export.log";then tail -15 "$root/results/export.log";exit 1;fi
sha256sum release/*
