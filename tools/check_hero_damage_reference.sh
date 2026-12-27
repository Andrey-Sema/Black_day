#!/usr/bin/env bash
# Current audit: 56 control hits match, 56 paid-vest GD hits expose missing effect.
# When native owns a dedicated per-squad vest field, set HERO_VEST_FIELD to its
# actual identifier to require all reference outcomes to match.
set -euo pipefail
cd "$(dirname "$0")/.."
cpp="${GODOT_CPP:-native/godot-cpp}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
flags=(-std=c++17 -O2 -ffp-contract=off -fno-fast-math -Wall -Wextra -Werror -Inative/src
  -isystem "$cpp/include" -isystem "$cpp/gen/include")
if [[ -n "${HERO_VEST_FIELD:-}" ]]; then
  [[ "$HERO_VEST_FIELD" =~ ^[a-zA-Z_][a-zA-Z_0-9]*$ ]] || exit 2
  flags+=("-DHERO_VEST_FIELD=$HERO_VEST_FIELD")
fi
"${CXX:-g++}" "${flags[@]}" tests/native/hero_damage_reference.cpp native/src/battle_events.cpp \
  "$cpp/bin/libgodot-cpp.linux.template_debug.x86_64.a" -pthread -o "$tmp/reference"
"${GODOT:-godot}" --headless --path . -s res://tools/qa/hero_damage_reference.gd >"$tmp/godot.log" 2>&1 || {
  tail -40 "$tmp/godot.log" >&2
  exit 1
}
if grep -E '(ERROR:|SCRIPT ERROR:)' "$tmp/godot.log" >&2; then exit 1; fi
grep '^DAMAGE ' "$tmp/godot.log" >"$tmp/trace"
"$tmp/reference" <"$tmp/trace"
sha256sum <"$tmp/trace"
