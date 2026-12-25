#!/usr/bin/env bash
# Usage: ./reproduce_mercenaries.sh /isolated/output [longbowman|arbalester] [erenwald|sarven]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
destination="${1:?provide an isolated output directory}"
role="${2:-}"
faction="${3:-}"
revision=production-r4
if [[ -f "$here/source-revision.txt" ]]; then read -r revision < "$here/source-revision.txt"; fi
case "$role" in ''|longbowman|arbalester) ;; *) exit 2;; esac
case "$faction" in ''|erenwald|sarven) ;; *) exit 2;; esac
if [[ -f "$here/source-roles.txt" ]]; then
    mapfile -t approved < "$here/source-roles.txt"
    if [[ -z "$role" && ${#approved[@]} == 1 ]]; then role="${approved[0]}"; fi
    if [[ -n "$role" ]]; then grep -Fxq "$role" "$here/source-roles.txt" || exit 2; fi
fi
bundle="$here/sources/$revision"
(cd "$bundle"; sha256sum -c --strict source.sha256)
mkdir -p "$destination"; export BD_RANGED_OUTPUT="$(cd "$destination" && pwd)"
export BD_INFANTRY_RIG="$bundle"
marker="$BD_RANGED_OUTPUT/source-receipt.sha256"
if [[ -e "$marker" ]]; then
    cmp -s "$marker" "$bundle/source.sha256" || { echo 'Wrong revision for output directory' >&2; exit 2; }
elif [[ -e "$BD_RANGED_OUTPUT/frames" ]]; then
    echo 'Existing frames have no pinned source receipt' >&2; exit 2
else
    cp "$bundle/source.sha256" "$marker"
fi
bash "$bundle/bake_mercenaries.sh" "$role" "$faction"
