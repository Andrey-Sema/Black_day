#!/usr/bin/env bash
# Check release guard behavior without using a Godot export template or a Windows host.
set -euo pipefail
source_script="$(realpath "$(dirname "$0")/../../tools/release/build.sh")"
d="$(mktemp -d)"
trap 'rm -rf "$d"' EXIT
repo="$d/repo"
mkdir -p "$repo/tools/release/updater" "$repo/bin"
dll=libblackday.windows.template_release.x86_64.dll
cp "$source_script" "$repo/tools/release/build.sh"
printf 'config/version="0.26.2"\n' > "$repo/project.godot"
printf 'locked foo' > "$repo/bin/$dll"
git -C "$repo" init -q
git -C "$repo" add .
git -C "$repo" -c user.name=Fixture -c user.email=fixture@example.invalid commit -qm fixture
head="$(git -C "$repo" rev-parse HEAD)"

cat >"$d/godot" <<'FAKE_ENGINE'
#!/usr/bin/env bash
set -euo pipefail
case " $* " in
    *' --version '*) printf '4.7.2.fixture\n';;
    *' --import '*) ;;
    *' --export-release '*)
        out="${@: -1}"
        printf 'fixture exe' >"$out"
        dll=libblackday.windows.template_release.x86_64.dll
        if [ "${MOCK_DLL_MISMATCH:-0}" = 1 ]; then
            printf 'wrong dll' >"${out%/*}/$dll"
        elif [ -f "bin/$dll" ]; then
            cp "bin/$dll" "${out%/*}/$dll"
        fi
        ;;
    *) exit 99;;
esac
FAKE_ENGINE
cat >"$d/go" <<'FAKE_GO'
#!/usr/bin/env bash
set -euo pipefail
while [ "$#" -gt 1 ]; do
    if [ "$1" = -o ]; then
        printf 'fixture updater' >"$2"
        exit 0
    fi
    shift
done
exit 99
FAKE_GO
chmod +x "$d/godot" "$d/go"

expect_failure() {
    local expected="$1"; shift
    if "$@" >"$d/run.log" 2>&1; then
        printf 'Expected failure: %s\n' "$expected" >&2
        exit 1
    fi
    grep -F -- "$expected" "$d/run.log"
}

export GODOT="$d/godot" GO="$d/go" BLACK_DAY_EXPECT_COMMIT="$head" BLACK_DAY_REQUIRE_NATIVE=1
run() { bash "$repo/tools/release/build.sh" windows; }
export BLACK_DAY_OUTPUT="$d/success"
run
cmp "$repo/bin/$dll" "$BLACK_DAY_OUTPUT/$dll"
grep -Fx "commit=$head" "$BLACK_DAY_OUTPUT/BlackDay.build.txt"
test -s "$BLACK_DAY_OUTPUT/BlackDayUpdater.exe"
(cd "$BLACK_DAY_OUTPUT" && sha256sum --check BlackDay.exe.sha256 "$dll.sha256")

expect_failure 'new or empty output directory' run
export BLACK_DAY_OUTPUT="$d/wrong"
MOCK_DLL_MISMATCH=1 expect_failure 'Exported Windows DLL differs' run
test ! -f "$BLACK_DAY_OUTPUT/BlackDay.build.txt"

printf '\nmodified\n' >>"$repo/project.godot"
expect_failure 'Expected a clean checkout' run
git -C "$repo" checkout -- project.godot
BLACK_DAY_EXPECT_COMMIT=0000000000000000000000000000000000000000 \
    expect_failure 'Expected a clean checkout' run
rm "$repo/bin/$dll"
BLACK_DAY_EXPECT_COMMIT='' expect_failure 'Missing required Windows Release native library' run

# Legacy/test exports can still intentionally run the GDScript reference.
BLACK_DAY_EXPECT_COMMIT='' BLACK_DAY_REQUIRE_NATIVE=0 BLACK_DAY_OUTPUT="$d/fallback" run
test -s "$d/fallback/BlackDay.exe"
test ! -f "$d/fallback/$dll"
printf '7 release guard cases passed.\n'
