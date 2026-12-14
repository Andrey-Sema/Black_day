#!/bin/bash
set -euo pipefail
date -u
for i in 1 2 3;do
 order=abcd;hold=aqxy
 if [ "$i" = 2 ];then order=dcba;hold=yxqa;fi
 if [ "$i" = 3 ];then order=bdac;hold=qyax;fi
 date -u;echo screen$i
 bash release.sh screen$i --sizes=300,600,1200 --layouts=guard,dense,spread,ridge --modes="$order" >/dev/null || { tail -7 results/rel-screen$i.log;exit 1; }
 date -u;echo hold$i
 bash release.sh hold$i --sizes=300,600,1200 --layouts=ridge --modes="$hold" >/dev/null || { tail -7 results/rel-hold$i.log;exit 1; }
done
date -u;echo parity
bash release.sh sig --sizes=300,600,1200 --layouts=guard,dense,spread,ridge --modes=abcd --proof >/dev/null
bash release.sh sigHold --sizes=300,600,1200 --layouts=ridge --modes=aqxy --proof >/dev/null
python3 report.py
date -u;echo complete
