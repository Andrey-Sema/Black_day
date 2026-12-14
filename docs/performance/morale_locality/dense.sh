#!/bin/bash
set -euo pipefail
for i in 1 2 3 4 5;do
  order=cd
  if [ "$i" = 2 ] || [ "$i" = 4 ];then order=dc;fi
  date -u;echo dense$i
  bash release.sh dense$i --modes="$order" --sizes=1200 --layouts=dense --ticks=600 >/dev/null
  if [ "$i" = 2 ] || [ "$i" = 4 ];then
    bash release.sh null$i --modes=aa --sizes=1200 --layouts=dense --ticks=600 >/dev/null
  fi
done
python3 report.py
date -u;echo tested
