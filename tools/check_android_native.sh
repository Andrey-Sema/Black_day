#!/usr/bin/env bash
# Verify the native Android libraries (or their copies extracted from the package).
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "$#" -eq 0 ]; then
	set -- bin/libblackday.android.template_debug.arm64.so bin/libblackday.android.template_release.arm64.so
fi
for library in "$@"; do
	[ -s "$library" ]
	readelf -h "$library" | grep -Eq 'Machine:.*AArch64'
	readelf --dyn-syms -W "$library" | grep -E 'GLOBAL.*DEFAULT.*black_day_library_init$'
	readelf -lW "$library" | python3 -c '
import sys
segments = [line.split() for line in sys.stdin if line.lstrip().startswith("LOAD ")]
if not segments or any(int(x[-1], 0) < 16384 or (int(x[1], 0) - int(x[2], 0)) % 16384 for x in segments):
    sys.exit("LOAD segment not 16 KiB aligned")
'
	if readelf -dW "$library" | grep -F 'libc++_shared.so'; then
		echo "Unexpected dynamic C++ runtime dependency" >&2
		exit 1
	fi
	echo "$library: AArch64, entry point and 16 KiB ELF segments verified"
done
