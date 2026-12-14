#!/bin/bash
# Run from the mark_jobs lab directory after lab.sh.
set -euo pipefail
for i in 1 2 3;do
  order='2 ref'
  if [ "$i" = 2 ];then order='ref 2';fi
  for arm in $order;do
    date -u; echo trial-$i-$arm
    bash release.sh trial-$i-$arm --sizes=600 --views=normal,pan --arms="$arm" --ticks=600 >/dev/null
  done
  python3 validate.py trial-$i ref 2
done
bash release.sh verification --sizes=600 --views=normal,pan --arms=ref,2 --ticks=600 --proof >/dev/null
python3 validate.py verification ref 2
date -u;echo done
