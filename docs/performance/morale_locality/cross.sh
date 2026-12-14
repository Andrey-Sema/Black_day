#!/bin/bash
set -euo pipefail
for i in 1 2 3 4 5; do
  order=acca
  if [ "$i" = 2 ] || [ "$i" = 4 ];then order=caac;fi
  date -u; echo cross$i
  bash release.sh cross$i --modes="$order" --sizes=300 --layouts=guard,ridge --ticks=600 >/dev/null
done
python3 report.py
date -u;echo crossed
