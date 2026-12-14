#!/bin/bash
set -euo pipefail
echo 4-arm smoke; date -u
bash release.sh smoke --sizes=300 --warmup=2 --ticks=8 --arms=ref,0,1,2 --views=normal,pan --proof >/dev/null
python3 validate.py smoke
for series in 1 2 3;do
  order='ref 0 1 2'
  if [ "$series" = 2 ];then order='2 1 0 ref';fi
  if [ "$series" = 3 ];then order='0 2 ref 1';fi
  for arm in $order;do
    echo screen-$series-$arm; date -u
    bash release.sh screen-$series-$arm --arms="$arm" --sizes=300,600,1200 --views=normal,pan >/dev/null
  done
  python3 validate.py screen-$series
done
echo signs;date -u
bash release.sh signs --sizes=300,600,1200 --arms=ref,0,1,2 --views=normal,pan --proof >/dev/null
python3 validate.py signs
echo done; date -u
