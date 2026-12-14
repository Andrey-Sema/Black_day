#!/bin/bash
set -euo pipefail
bash release.sh start --modes=ac --sizes=1200,5000 --layouts=ridge --warmup=12 --ticks=40
for i in 1 2 3; do
  order=ac; if [ "$i" = 2 ]; then order=ca;fi
  date -u;echo "release$i"
  bash release.sh m$i --modes=$order --sizes=300,600,1200 --layouts=ridge,guard >/dev/null
  date -u;echo "release$i-large"
  bash release.sh xl$i --modes=$order --sizes=5000 --layouts=ridge >/dev/null
done
echo checked

python3 report.py
for i in 1 2;do
  order=ac; if [ "$i" = 2 ];then order=ca;fi
  date -u;echo long$i
  bash release.sh long$i --modes="$order" --sizes=300,600,1200 --layouts=ridge,guard --ticks=600 >/dev/null || { tail -15 results/rel-long$i.log;exit 1; }
  date -u;echo noise$i
  bash release.sh noise$i --modes=aa --sizes=300,600,1200 --layouts=ridge,guard >/dev/null
done
date -u;echo signatures
bash release.sh sig-main --modes=ac --sizes=300,600,1200 --layouts=ridge,guard --proof >/dev/null
bash release.sh sig-xl --modes=ac --sizes=5000 --layouts=ridge --proof >/dev/null
bash release.sh sig-story --modes=ac --sizes=0 --layouts=ridge --warmup=980 --proof >/dev/null
python3 report.py
echo controlled

date -u; echo long3
bash release.sh long3 --modes=ac --sizes=300,600,1200 --layouts=ridge,guard --ticks=600 >/dev/null
date -u; echo aaLong
bash release.sh aaLong --modes=aa --sizes=300,600,1200 --layouts=ridge,guard --ticks=600 >/dev/null
python3 report.py
date -u;echo extended

for i in 4 5;do
  order=ca; if [ "$i" = 5 ];then order=ac;fi
  date -u;echo long$i
  bash release.sh long$i --modes="$order" --sizes=300,600,1200 --layouts=ridge,guard --ticks=600 >/dev/null
done
python3 report.py
date -u; echo confirmed
