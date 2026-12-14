#!/usr/bin/env bash
# Build only for the isolated Linux observer. Never copy to the shipping bin directory.
set -euo pipefail
cd "$(dirname "$0")/../.."
CPP="${GODOT_CPP:-native/godot-cpp}"
: "${1:?destination temporary lab directory}"
test -f "$1/src/sim/soldier_batch.gd"
grep -q "static var observe: Callable" "$1/src/sim/soldier_batch.gd"
extra=()
if [[ "${SHADOW_SANITIZE:-0}" == 1 ]]; then
  extra+=(-DASAN_ENABLED -DUBSAN_ENABLED -fsanitize=address,undefined -fno-omit-frame-pointer -g)
fi
g++ "${extra[@]}" -std=c++17 -O2 -fPIC -shared -fvisibility=hidden -ffp-contract=off -fno-fast-math \
  -Wall -Wextra -Werror -isystem "$CPP/include" -isystem "$CPP/gen/include" \
  native/shadow/shadow.cpp "$CPP/bin/libgodot-cpp.linux.template_debug.x86_64.a" \
  -pthread -o "$1/geometry.so"
cat >"$1/geometry.gdextension" <<'EOF'
[configuration]
entry_symbol = "shadow_init"
compatibility_minimum = "4.7"
[libraries]
linux.debug.x86_64 = "res://geometry.so"
EOF
if ! grep -q '^res://geometry.gdextension$' "$1/.godot/extension_list.cfg"; then
  echo 'res://geometry.gdextension' >> "$1/.godot/extension_list.cfg"
fi
