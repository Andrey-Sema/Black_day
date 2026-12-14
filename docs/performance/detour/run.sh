#!/bin/bash
set -eu
date -u;echo smoke
bash release.sh parity --sizes=300,600,1200 --layouts=spread,dense,siege,ridge --modes=ab --proof >/dev/null
for i in 1 2 3;do
  order=ab; if [ "$i" = 2 ]; then order=ba; fi
  date -u;echo short$i
  bash release.sh short$i --sizes=300,600,1200 --layouts=spread,dense,siege,ridge --modes="$order" >/dev/null
done
for i in 1 2 3 4 5;do
  order=ab; if [ "$i" = 2 ] || [ "$i" = 4 ]; then order=ba; fi
  date -u;echo long$i
  bash release.sh long$i --sizes=1200 --layouts=ridge --modes="$order" --ticks=600 >/dev/null
done
date -u;echo proof-long
bash release.sh proof-long --sizes=1200 --layouts=ridge --modes=ab --ticks=600 --proof >/dev/null
date -u;echo done
