#!/usr/bin/env bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
destination="${1:?provide an isolated output directory}"
case "${2:-}" in ''|erenwald|sarven) ;; *) exit 2;; esac
for faction in erenwald sarven; do
    [[ -z ${2:-} || "$2" = "$faction" ]] || continue
    revision=production-r6
    [[ "$faction" = erenwald ]] || revision=production-r7-sarven
    bundle="$here/sources/$revision"
    (cd "$bundle"; sha256sum -c --strict source.sha256)
    out="$destination"
    [[ -n ${2:-} ]] || out="$destination/$faction"
    mkdir -p "$out"; export BD_RANGED_OUTPUT="$(cd "$out" && pwd)"
    export BD_INFANTRY_RIG="$bundle"
    marker="$BD_RANGED_OUTPUT/source-receipt.sha256"
    if [[ -e "$marker" ]]; then
        cmp -s "$marker" "$bundle/source.sha256" || exit 2
    elif [[ -e "$BD_RANGED_OUTPUT/frames" ]]; then
        echo 'Existing frames have no matching source receipt' >&2; exit 2
    else
        cp "$bundle/source.sha256" "$marker"
    fi
    bash "$bundle/bake_contract_gunner.sh" "$faction"
done
