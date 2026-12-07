#!/usr/bin/env bash
# Packages an existing checkout with the matching official Godot export templates.
set -euo pipefail
cd "$(dirname "$0")/../.."

engine="${GODOT:-godot}"
# The game's version (project.godot application/config/version) names the output folder.
version="$(sed -n 's/^config\/version="\(.*\)"$/\1/p' project.godot)"
output="${BLACK_DAY_OUTPUT:-$PWD/export/$version}"
target="${1:-desktop}"
mkdir -p "$output"
output="$(realpath "$output")"
export GODOT_SILENCE_ROOT_WARNING=1
"$engine" --headless --path . --import --quiet

# The native kernels (bin/, docs/CPP_MODULES.md) are exported next to the game as a separate
# library: BlackDay.exe needs libblackday.windows.template_release.x86_64.dll beside it (the
# game still runs without it, on the slower GDScript reference).
native_library() {
    local file="$1"
    if [ ! -f "bin/$file" ]; then
        printf 'warning: bin/%s is missing (tools/build_native.sh); the export runs the GDScript reference\n' "$file" >&2
        return
    fi
    test -s "$output/$file"
    (cd "$output" && sha256sum "$file" > "$file.sha256")
}

build() {
    local preset="$1"
    local mode="$2"
    local file="$3"
    "$engine" --headless --path . "$mode" "$preset" "$output/$file"
    test -s "$output/$file"
    (cd "$output" && sha256sum "$file" > "$file.sha256")
}

windows_updater() {
    local go_engine="${GO:-go}"
    (
        cd tools/release/updater
        GOOS=windows GOARCH=amd64 CGO_ENABLED=0 "$go_engine" build -trimpath \
            -ldflags="-H=windowsgui -s -w" -o "$output/BlackDayUpdater.exe" .
    )
    test -s "$output/BlackDayUpdater.exe"
}

case "$target" in
    linux)
        build Linux --export-release BlackDay.x86_64
        native_library libblackday.linux.template_release.x86_64.so
        ;;
    windows)
        build Windows --export-release BlackDay.exe
        native_library libblackday.windows.template_release.x86_64.dll
        windows_updater
        ;;
    desktop)
        build Linux --export-release BlackDay.x86_64
        native_library libblackday.linux.template_release.x86_64.so
        build Windows --export-release BlackDay.exe
        native_library libblackday.windows.template_release.x86_64.dll
        windows_updater
        ;;
    android-preview)
        tools/check_android_native.sh bin/libblackday.android.template_debug.arm64.so
        build Android --export-debug BlackDay-preview.apk
        python3 tools/check_android_apk.py "$output/BlackDay-preview.apk" \
            bin/libblackday.android.template_debug.arm64.so
        ;;
    android-store)
        tools/check_android_native.sh bin/libblackday.android.template_release.arm64.so
        build "Android Store" --export-release BlackDay.aab
        ;;
    *)
        printf 'Unknown build target: %s\n' "$target" >&2
        exit 2
        ;;
esac
