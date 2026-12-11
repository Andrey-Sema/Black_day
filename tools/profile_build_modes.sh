#!/usr/bin/env bash
# Times the battle step in the official debug and release export templates, the engines inside
# the preview APK and the release APK (docs/performance/ANDROID_RELEASE.md). The editor is a debug
# build, so it cannot show the difference. Copies the project to a temporary folder, makes
# tools/profile_native_execution.gd its main loop (a template cannot run a script or a folder),
# exports a pack and runs both templates on it in alternating rounds, with the Linux libraries.
# Usage: tools/profile_build_modes.sh [rounds] [units]       (3 rounds, 1200 units)
#   needs: Godot 4.7.2 and its Linux export templates (linux_debug/release.x86_64)
set -euo pipefail
cd "$(dirname "$0")/.."
engine="${GODOT:-godot}"
rounds="${1:-3}"
units="${2:-1200}"
templates="${GODOT_TEMPLATES:-$HOME/.local/share/godot/export_templates/4.7.2.stable}"
for kind in debug release; do
    if [ ! -x "$templates/linux_$kind.x86_64" ]; then
        printf 'missing %s/linux_%s.x86_64 (Godot export templates)\n' "$templates" "$kind" >&2
        exit 1
    fi
done
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/project" "$work/run"
git ls-files -z -- . ':!native/godot-cpp' | xargs -0 cp --parents -t "$work/project"
cp bin/libblackday.linux.template_*.x86_64.so "$work/run/"
(
    cd "$work/project"
    sed -i '1a class_name ProfileNativeExecution' tools/profile_native_execution.gd
    sed -i 's#^run/main_scene=.*#&\nrun/main_loop_type="ProfileNativeExecution"#' project.godot
    sed -i 's#^exclude_filter="tests/\*,tools/\*,#exclude_filter="tests/*,#' export_presets.cfg
    export GODOT_SILENCE_ROOT_WARNING=1
    "$engine" --headless --path . --import --quiet >/dev/null 2>&1 || true
    "$engine" --headless --path . --export-pack Linux "$work/run/game.pck" >/dev/null 2>&1
)
test -s "$work/run/game.pck"
for kind in debug release; do
    cp "$templates/linux_$kind.x86_64" "$work/run/$kind.x86_64"
    ln -s game.pck "$work/run/$kind.pck"
done
for round in $(seq "$rounds"); do
    for kind in debug release; do
        printf '%s round %s: ' "$kind" "$round"
        "$work/run/$kind.x86_64" --headless -- --units="$units" --mode=reference 2>&1 \
            | grep -E '^reference units=' || { echo "failed"; exit 1; }
    done
done
