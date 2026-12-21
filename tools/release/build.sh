#!/usr/bin/env bash
# Packages an existing checkout with the matching official Godot export templates.
set -euo pipefail
cd "$(dirname "$0")/../.."

engine="${GODOT:-godot}"
# The game's version (project.godot application/config/version) names the output folder.
version="$(sed -n 's/^config\/version="\(.*\)"$/\1/p' project.godot)"
output="${BLACK_DAY_OUTPUT:-$PWD/export/$version}"
target="${1:-desktop}"
expected_commit="${BLACK_DAY_EXPECT_COMMIT:-}"
require_native="${BLACK_DAY_REQUIRE_NATIVE:-0}"
windows_dll="libblackday.windows.template_release.x86_64.dll"
demo="${BLACK_DAY_DEMO:-0}"
windows_preset="Windows"

# These read-only workflows have no dispatch inputs for the demo. On the one
# private ref they must exercise the real Windows Demo export, not the ordinary game.
if [ "${GITHUB_ACTIONS:-}" = true ] && [ "${GITHUB_EVENT_NAME:-}" = workflow_dispatch ] &&
    [ "${GITHUB_REF:-}" = refs/heads/release/act1-demo-windows ]; then
    case "${GITHUB_WORKFLOW:-}" in
        "Package PC builds"|"Windows release check")
            if [ "${BLACK_DAY_DEMO:-1}" != 1 ]; then
                printf 'The private demo ref must export the Windows Demo preset\n' >&2
                exit 2
            fi
            demo=1
            if [ "$GITHUB_WORKFLOW" = "Package PC builds" ]; then
                expected_commit="${BLACK_DAY_EXPECT_COMMIT:-${GITHUB_SHA:?}}"
            fi
            ;;
    esac
fi
case "$demo" in
    0) ;;
    1)
        case "$target" in
            windows|desktop) ;;
            *) printf 'BLACK_DAY_DEMO=1 requires the windows or desktop target\n' >&2; exit 2 ;;
        esac
        if ! awk '
            /^\[preset\.[0-9]+\]$/ { wanted = 0 }
            /^name="Windows Demo"$/ { wanted = 1 }
            wanted && /^custom_features="demo"$/ { found = 1 }
            END { exit !found }
        ' export_presets.cfg; then
            printf 'Missing Windows Demo preset with the demo feature\n' >&2
            exit 2
        fi
        windows_preset="Windows Demo"
        require_native=1
        ;;
    *) printf 'BLACK_DAY_DEMO must be 0 or 1\n' >&2; exit 2 ;;
esac

# A published build should be auditable and must not reuse artifacts from a previous export.
check_checkout() {
    local actual
    actual="$(git rev-parse --verify HEAD)"
    if [ "$actual" != "$expected_commit" ] || [ -n "$(git status --porcelain)" ]; then
        printf 'Expected a clean checkout at %s (found %s)\n' "$expected_commit" "$actual" >&2
        return 1
    fi
}

if [ -n "$expected_commit" ]; then
    [[ "$expected_commit" =~ ^[0-9a-f]{40}$ ]] || {
        printf 'BLACK_DAY_EXPECT_COMMIT must be a full lowercase Git SHA\n' >&2
        exit 2
    }
    check_checkout
    if [ -d "$output" ] && [ -n "$(find "$output" -mindepth 1 -maxdepth 1 -print -quit)" ]; then
        printf 'Use a new or empty output directory for the verified build\n' >&2
        exit 1
    fi
fi

if [ "$require_native" = 1 ] && [[ "$target" = windows || "$target" = desktop ]]; then
    test -s "bin/$windows_dll" || {
        printf 'Missing required Windows Release native library: bin/%s\n' "$windows_dll" >&2
        exit 1
    }
fi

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
    if [ "$require_native" = 1 ] && [ "$file" = "$windows_dll" ]; then
        cmp -s "bin/$file" "$output/$file" || {
            printf 'Exported Windows DLL differs from the verified checkout\n' >&2
            return 1
        }
    fi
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

# The release APK is signed with the release keystore when GODOT_ANDROID_KEYSTORE_RELEASE_* are set,
# otherwise with the Godot editor's debug key: then it installs over the preview APK and keeps
# its saves (same package, same signature).
release_or_debug_key() {
    if [ -n "${GODOT_ANDROID_KEYSTORE_RELEASE_PATH:-}" ]; then
        return
    fi
    local keystore="${BLACK_DAY_DEBUG_KEYSTORE:-$HOME/.local/share/godot/keystores/debug.keystore}"
    if [ ! -f "$keystore" ]; then
        printf 'No release keystore and no debug key at %s: open the Godot editor once,' "$keystore" >&2
        printf ' or set BLACK_DAY_DEBUG_KEYSTORE\n' >&2
        exit 1
    fi
    export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$keystore"
    export GODOT_ANDROID_KEYSTORE_RELEASE_USER="${BLACK_DAY_DEBUG_KEYSTORE_USER:-androiddebugkey}"
    export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD="${BLACK_DAY_DEBUG_KEYSTORE_PASSWORD:-android}"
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
        build "$windows_preset" --export-release BlackDay.exe
        native_library "$windows_dll"
        windows_updater
        ;;
    desktop)
        build Linux --export-release BlackDay.x86_64
        native_library libblackday.linux.template_release.x86_64.so
        build "$windows_preset" --export-release BlackDay.exe
        native_library "$windows_dll"
        windows_updater
        ;;
    android-preview)
        tools/check_android_native.sh bin/libblackday.android.template_debug.arm64.so
        build Android --export-debug BlackDay-preview.apk
        python3 tools/check_android_apk.py "$output/BlackDay-preview.apk" \
            bin/libblackday.android.template_debug.arm64.so
        ;;
    android-apk)
        # Release engine and release native kernels: what a player gets, for measuring speed on
        # a phone (docs/performance/ANDROID_RELEASE.md). The preview APK is the debug build.
        release_or_debug_key
        tools/check_android_native.sh bin/libblackday.android.template_release.arm64.so
        build Android --export-release BlackDay.apk
        python3 tools/check_android_apk.py "$output/BlackDay.apk" \
            bin/libblackday.android.template_release.arm64.so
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

if [ -n "$expected_commit" ]; then
    check_checkout
    {
        printf 'commit=%s\nversion=%s\ntarget=%s\n' "$expected_commit" "$version" "$target"
        printf 'godot=%s\n' "$("$engine" --version)"
    } > "$output/BlackDay.build.txt"
fi
