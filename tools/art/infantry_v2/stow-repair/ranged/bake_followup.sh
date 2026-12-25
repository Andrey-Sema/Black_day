#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dest="${1:?give output folder}"
role_only="${2:-}"
fac_only="${3:-}"
mkdir -p "$dest"
dest="$(cd "$dest" && pwd)"
for entry in "erenwald pavise production-r48-pavise" "sarven pavise production-r48-pavise" "erenwald crossbowman production-r50-crossbow-erenwald" "sarven crossbowman production-r49-crossbow"; do
 read -r f role rev <<<"$entry"
 [[ -z "$role_only" || "$role_only" = "$role" ]] || continue
 [[ -z "$fac_only" || "$fac_only" = "$f" ]] || continue
 source="$PWD/sources/$rev"
 (cd "$source"; sha256sum -c --quiet --strict source.sha256)
 BD_INFANTRY_RIG="$source" BD_RANGED_OUTPUT="$dest" bash "$source/run_batch.sh" "$role" "$f"
done
