#!/bin/bash
set -euo pipefail
date -u;cp probe.gd.txt candidate.gd;bash export.sh
bash release.sh smoke --sizes=300 --layouts=guard,ridge,dense,spread --modes=abcd --warmup=3 --ticks=5 --proof >/dev/null || { tail -20 results/rel-smoke.log;exit 1; }
grep -E 'RELEASE_PROBE|CONTRACT' results/rel-smoke.log
bash release.sh smokeQ --sizes=300 --layouts=ridge --modes=aqxy --warmup=4 --ticks=6 --proof >/dev/null || { tail -20 results/rel-smokeQ.log;exit 1; }
grep -E 'RELEASE_PROBE|CONTRACT' results/rel-smokeQ.log
echo "smoke-ok"
