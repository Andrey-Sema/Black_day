set -euo pipefail
for i in 1 2 3; do
  order=abcd
  if [ "$i" = 2 ];then order=dcba;fi
  if [ "$i" = 3 ];then order=bdac;fi
  date -u;echo factor$i
  bash release.sh factor$i --modes="$order" --sizes=300,600,1200 --layouts=ridge,guard,dense,spread >/dev/null || { tail -12 results/rel-factor$i.log;exit 1; }
done
date -u; echo factorProof
bash release.sh sig-factor --modes=abcd --sizes=300,600,1200 --layouts=ridge,guard,dense,spread --proof >/dev/null
python3 report.py
date -u;echo factored
