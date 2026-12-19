#!/usr/bin/env bash
# The game loads the checked-in Linux extensions before CI rebuilds anything.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
export LC_ALL=C

if ! system_glibc=$(getconf GNU_LIBC_VERSION); then
  echo "Cannot determine the Linux runner's glibc version (getconf GNU_LIBC_VERSION)." >&2
  exit 1
fi
if [[ ! "$system_glibc" =~ ^glibc[[:space:]]+([0-9]+(\.[0-9]+)+)$ ]]; then
  echo "Unexpected getconf GNU_LIBC_VERSION output: $system_glibc" >&2
  exit 1
fi
host="${BASH_REMATCH[1]}"
# The committed library also targets machines older than this particular runner.
ceiling=2.38

# Android .so files use bionic and must not be included. Inspect only tracked Linux .so files.
mapfile -d '' -t libraries < <(git ls-files -z -- ':(glob)bin/*.linux.*.so')
if (( ${#libraries[@]} == 0 )); then
  echo "No tracked Linux libraries found (bin/*.linux.*.so)." >&2
  exit 1
fi

printf 'Linux runner glibc: %s; project ABI ceiling: GLIBC_%s\n' "$host" "$ceiling"
result=0
for library in "${libraries[@]}"; do
  if ! details=$(objdump -T -- "$library" | awk -v host="$host" -v ceiling="$ceiling" '
    # Compare all version components as numbers. A missing component is zero.
    function newer(a, b, aa, bb, na, nb, i) {
      na = split(a, aa, ".")
      nb = split(b, bb, ".")
      for (i = 1; i <= na || i <= nb; i++) {
        if (aa[i] + 0 != bb[i] + 0) return aa[i] + 0 > bb[i] + 0
      }
      return 0
    }
    /\*UND\*/ {
      for (i = 1; i < NF; i++) {
        if ($i !~ /^\(GLIBC_[0-9]+(\.[0-9]+)+\)$/) continue
        version = substr($i, 8, length($i) - 8)
        if (maximum == "" || newer(version, maximum)) {
          maximum = version
          symbol = $NF
        }
      }
    }
    END {
      if (maximum == "") print "none 0 0"
      else print maximum, newer(maximum, host), newer(maximum, ceiling), symbol
    }
  '); then
    printf '%s: cannot inspect dynamic symbols with objdump -T.\n' "$library" >&2
    result=1
    continue
  fi
  read -r required above_host above_ceiling symbol <<< "$details"
  if [[ "$required" == none ]]; then
    printf '%s: no numeric GLIBC imports.\n' "$library"
    continue
  fi
  if [[ "$above_host" == 1 ]]; then
    printf '%s: requires GLIBC_%s (symbol %s), but runner provides glibc %s.\n' \
      "$library" "$required" "$symbol" "$host" >&2
    result=1
  fi
  if [[ "$above_ceiling" == 1 ]]; then
    printf '%s: requires GLIBC_%s (symbol %s), above project ABI ceiling GLIBC_%s.\n' \
      "$library" "$required" "$symbol" "$ceiling" >&2
    result=1
  fi
  if [[ "$above_host" == 0 && "$above_ceiling" == 0 ]]; then
    printf '%s: highest imported version GLIBC_%s (%s).\n' "$library" "$required" "$symbol"
  fi
done

if (( result != 0 )); then
  echo "Rebuild on Ubuntu 24.04 or use the Native libraries CI artifact, then recheck imports." >&2
fi
exit "$result"
