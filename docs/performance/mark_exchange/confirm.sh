#!/bin/bash
set -euo pipefail
for i in 1 2 3;do
  order='ref double'
  if [ "$i" = 2 ];then order='double ref';fi
  for arm in $order;do
    date -u; echo confirm-$i-$arm
    bash release.sh confirm-$i-$arm --sizes=1200 --views=normal,pan --arms="$arm" --ticks=600 >/dev/null
  done
  python3 validate.py confirm-$i ref double
done
date -u;echo done
