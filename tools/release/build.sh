#!/usr/bin/env bash
# Packages an existing checkout with the matching official Godot export templates.
set -euo pipefail
cd "$(dirname "$0")/../.."

engine="${GODOT:-godot}"
output="${BLACK_DAY_OUTPUT:-$PWD/export/0.12.0}"
target="${1:-desktop}"
mkdir -p "$output"
output="$(realpath "$output")"
export GODOT_SILENCE_ROOT_WARNING=1
"$engine" --headless --path . --import --quiet

build() {
    local preset="$1"
    local mode="$2"
    local file="$3"
    "$engine" --headless --path . "$mode" "$preset" "$output/$file"
    test -s "$output/$file"
    (cd "$output" && sha256sum "$file" > "$file.sha256")
}

case "$target" in
    linux)
        build Linux --export-release BlackDay.x86_64
        ;;
    windows)
        build Windows --export-release BlackDay.exe
        ;;
    desktop)
        build Linux --export-release BlackDay.x86_64
        build Windows --export-release BlackDay.exe
        ;;
    android-preview)
        build Android --export-debug BlackDay-preview.apk
        ;;
    android-store)
        build "Android Store" --export-release BlackDay.aab
        ;;
    *)
        printf 'Unknown build target: %s\n' "$target" >&2
        exit 2
        ;;
esac
