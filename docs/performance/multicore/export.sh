set -eu
export HOME="$PWD/home"
godot --headless --path lab --import > import.log 2>&1
godot --headless --path lab --export-pack Linux "$PWD/run/bench.pck" > export.log 2>&1
