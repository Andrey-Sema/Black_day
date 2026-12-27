#!/usr/bin/env bash
# Standalone defense profile oracle; no Godot, native library, or assets required.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
"${CXX:-g++}" -std=c++17 -Wall -Wextra -Werror -Inative/src \
  tests/native/defense_profile.cpp -o "$tmp/defense_profile"
"$tmp/defense_profile"
