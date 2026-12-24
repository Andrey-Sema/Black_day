#!/usr/bin/env bash
# Usage: ./reproduce_capsule.sh /path/to/output <role> [faction]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
out="${1:?provide an output directory}"
role="${2:-}"
case "$role" in archer|crossbowman|pavise) ;; *) exit 2 ;; esac
case "${3:-}" in ""|erenwald|sarven) ;; *) exit 2 ;; esac
mkdir -p "$out"
export BD_RANGED_OUTPUT="$(cd "$out" && pwd)"
for faction in erenwald sarven; do
    [[ -z ${3:-} || "$faction" = "$3" ]] || continue
    case "$role:$faction" in
      archer:*) release=production-r46 ;;
      crossbowman:erenwald) release=production-r50-crossbow-erenwald ;;
      crossbowman:sarven) release=production-r49-crossbow ;;
      pavise:*) release=production-r48-pavise ;;
    esac
    bundle="$here/$release"
    [[ -f "$bundle/source.sha256" ]] || bundle="$here/sources/$release"
    test -f "$bundle/source.sha256"
    (cd "$bundle"; sha256sum -c --strict source.sha256)
    export BD_INFANTRY_RIG="$bundle"
    bash "$bundle/run_batch.sh" "$role" "$faction"
done
