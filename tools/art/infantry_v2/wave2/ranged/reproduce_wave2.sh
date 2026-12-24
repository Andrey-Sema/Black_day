#!/usr/bin/env bash
# Usage: ./reproduce_wave2.sh /path/to/output <role> [faction]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
out="${1:?provide an output directory}"
role="${2:-}"
case "$role" in arquebusier|slinger) ;; *) exit 2 ;; esac
case "${3:-}" in ""|erenwald|sarven) ;; *) exit 2 ;; esac
mkdir -p "$out"
export BD_RANGED_OUTPUT="$(cd "$out" && pwd)"
for faction in erenwald sarven; do
    [[ -z ${3:-} || "$faction" = "$3" ]] || continue
    release="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))[sys.argv[2]][sys.argv[3]])' "$here/source-revisions.json" "$role" "$faction")"
    bundle="$here/sources/$release"
    (cd "$bundle"; sha256sum -c --strict source.sha256)
    export BD_INFANTRY_RIG="$bundle"
    bash "$bundle/run_wave2_batch.sh" "$role" "$faction"
done
