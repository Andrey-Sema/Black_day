#!/bin/bash
set -euo pipefail
echo 2-arm smoke; date -u
bash release.sh smoke --sizes=300 --warmup=2 --ticks=8 --arms=ref,double --views=normal,pan --proof >/dev/null
python3 validate.py smoke
for series in 1 2 3;do
  order='ref double'
  if [ "$series" = 2 ];then order='double ref';fi
  for arm in $order;do
    echo screen-$series-$arm; date -u
    bash release.sh screen-$series-$arm --arms="$arm" --sizes=300,600,1200 --views=normal,pan >/dev/null
  done
  python3 validate.py screen-$series
done
echo signs;date -u
bash release.sh signs --sizes=300,600,1200 --arms=ref,double --views=normal,pan --proof >/dev/null
python3 validate.py signs
echo done; date -u
