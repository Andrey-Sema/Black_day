#!/usr/bin/env bash
# Builds a Windows release candidate of one clean commit with the existing build scripts and
# stamps that commit's SHA into the DLL and the executable (docs/release/WINDOWS_RELEASE_CHECK.md).
#   tools/release/build_checked_windows.sh <full-sha> <new-output-folder>
# Needs Linux or WSL with MinGW-w64, SCons, Go and Godot 4.7.2 with its Windows export template
# (GODOT=, SCONS=, GO=, PYTHON= pick other binaries; optional LLVM_MINGW_ROOT). Writes
# <out>/files (BlackDay.exe, the
# DLL, the updater and their .sha256) and <out>/release (BlackDay-<version>-Windows-x64.zip
# and windows-x64.json, packed by windows_channel.py). Publishes nothing and changes no
# branch; the only tracked file it rewrites is bin/<the Windows release DLL>.
set -euo pipefail
cd "$(dirname "$0")/../.."

commit="${1:-}"
out="${2:-}"
if ! [[ "$commit" =~ ^[0-9a-f]{40}$ ]] || [ -z "$out" ]; then
    printf 'usage: %s <full lowercase Git SHA> <new output folder>\n' "$0" >&2
    exit 2
fi
dll=libblackday.windows.template_release.x86_64.dll
stamp=data/build_stamp.json
python="${PYTHON:-python3}"
scons="${SCONS:-scons}"
native_toolchain=()
if [ -n "${LLVM_MINGW_ROOT:-}" ]; then
    test -x "$LLVM_MINGW_ROOT/bin/clang"
    native_toolchain=(use_llvm=yes use_static_cpp=no blackday_llvm_mingw=yes "mingw_prefix=$LLVM_MINGW_ROOT")
fi

# The checkout is the commit under test, with nothing changed but the DLL this script builds.
clean() {
    [ "$(git rev-parse --verify HEAD)" = "$commit" ] &&
        [ -z "$(git status --porcelain -- . ":(exclude)bin/$dll")" ]
}
if ! clean; then
    printf 'Expected a clean checkout at %s (found %s)\n' "$commit" "$(git rev-parse HEAD)" >&2
    exit 1
fi
if [ -e "$out" ] && [ -n "$(find "$out" -mindepth 1 -maxdepth 1 -print -quit)" ]; then
    printf 'Use a new or empty output folder: %s\n' "$out" >&2
    exit 1
fi
if [ -e "$stamp" ]; then
    printf '%s already exists: remove it (it belongs to one export only)\n' "$stamp" >&2
    exit 1
fi
mkdir -p "$out"
out="$(realpath "$out")"

# 1. The DLL from these sources, with the SHA compiled in (NativeKernels.build_commit).
rm -f "bin/$dll"
(
    cd native
    "$scons" platform=windows use_mingw=yes target=template_release "blackday_commit=$commit" \
        "${native_toolchain[@]}" verbose=yes -j4
) 2>&1 | tee "$out/native-build.log"
if grep -Eq -- '-ffast-math|-Ofast|-funsafe-math-optimizations|-ffp-contract=(fast|on)' \
    "$out/native-build.log"; then
    printf 'Forbidden floating-point flag in the native build\n' >&2
    exit 1
fi
"$python" tools/release/release_check.py inspect --commit "$commit" --dll "bin/$dll"

# 2. The executable, with the SHA in its embedded data; the stamp lives for this export only.
trap 'rm -f "$stamp"' EXIT
"$python" tools/release/release_check.py stamp --commit "$commit" >/dev/null
BLACK_DAY_REQUIRE_NATIVE=1 BLACK_DAY_OUTPUT="$out/files" tools/release/build.sh windows
rm -f "$stamp"
if ! clean; then
    printf 'The build changed tracked files\n' >&2
    exit 1
fi
cmp "bin/$dll" "$out/files/$dll" || {
    printf 'The exported DLL differs from the one built from %s\n' "$commit" >&2
    exit 1
}
"$python" tools/release/release_check.py inspect --commit "$commit" \
    --exe "$out/files/BlackDay.exe" --dll "$out/files/$dll"

# 3. The ZIP and its manifest, packed as the release channel packs them.
"$python" tools/release/windows_channel.py pack "$out/files" "$out/release"
printf '%s\n' "$commit" >"$out/release/commit.txt"
printf 'Built %s from %s\n' "$(find "$out/release" -name '*.zip' -print -quit)" "$commit"
