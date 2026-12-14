#!/bin/bash
set -euo pipefail
for i in 1 2 3 4 5;do
  order=abcd; hold=aqxy
  if [ "$i" = 2 ] || [ "$i" = 4 ]; then order=dcba;hold=yxqa; fi
  if [ "$i" = 3 ]; then order=bdac;hold=qyax; fi
  if [ "$i" = 5 ]; then order=cadb; fi
  date -u;echo long$i
  bash release.sh long$i --modes="$order" --sizes=1200 --layouts=spread,guard,dense --ticks=600 >/dev/null
  if [ "$i" -lt 4 ];then
    date -u;echo carry$i
    bash release.sh carry$i --modes="$hold" --sizes=1200 --layouts=ridge --ticks=600 >/dev/null
  fi
done
date -u;echo long-sign
bash release.sh siglong --modes=abcd --sizes=1200 --layouts=spread,guard,dense --ticks=600 --proof >/dev/null
bash release.sh sigcarry --modes=aqxy --sizes=1200 --layouts=ridge --ticks=600 --proof >/dev/null
python3 report.py
date -u;echo done
