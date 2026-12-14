#!/usr/bin/env bash
# Independent Godot oracle, ordinary C++ consumer. No installation, no scene changes.
set -euo pipefail
cd "$(dirname "$0")/.."
cpp="${GODOT_CPP:-native/godot-cpp}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
flags=(-std=c++17 -O2 -ffp-contract=off -fno-fast-math -Wall -Wextra -Werror -Inative/src
  -isystem "$cpp/include" -isystem "$cpp/gen/include")
if [[ "${SANITIZE:-0}" == 1 ]]; then
  flags+=(-DASAN_ENABLED -DUBSAN_ENABLED -fsanitize=address,undefined -fno-omit-frame-pointer -fno-sanitize-recover=all -g -no-pie)
fi
"${CXX:-g++}" "${flags[@]}" tests/native/battle_events.cpp native/src/battle_events.cpp \
  "$cpp/bin/libgodot-cpp.linux.template_debug.x86_64.a" -pthread -o "$tmp/replay"
"${GODOT:-godot}" --headless --path . -s res://tools/siege_events.gd >"$tmp/godot.log" 2>&1 || {
  tail -40 "$tmp/godot.log" >&2
  exit 1
}
if grep -E '(ERROR:|SCRIPT ERROR:)' "$tmp/godot.log" >&2; then exit 1; fi
grep '^B4 ' "$tmp/godot.log" >"$tmp/trace"
"$tmp/replay" <"$tmp/trace"
# Detect even a one-bit RNG discrepancy; a rounded decimal conversion would miss it.
python3 - "$tmp/trace" >"$tmp/negative" <<'PY'
import sys
changed = False
for line in open(sys.argv[1], encoding="ascii"):
    if not changed and line.startswith("B4 WORLD "):
        fields = line.split()
        fields[4] = str(int(fields[4]) ^ 1)
        line = " ".join(fields) + "\n"
        changed = True
    print(line, end="")
assert changed
PY
if "$tmp/replay" <"$tmp/negative" >"$tmp/failure" 2>&1; then
  echo "Accepted a corrupted RNG result" >&2
  exit 1
fi
grep -q '^reference: WORLD ' "$tmp/failure"
echo "Rejected corrupted RNG checkpoint"
sha256sum <"$tmp/trace"
if [[ -n "${TRACE_OUT:-}" ]]; then cp "$tmp/trace" "$TRACE_OUT"; fi
