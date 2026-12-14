set -eu
export HOME="$PWD/home"
for scene in dense ridge; do
  for n in 1200 2500 5000 10000; do
    echo "$(date -u) $scene $n"
    run/bench.x86_64 --headless -- --formation="$scene" --units="$n" --repeat=3 --warmup=12 --ticks=40 --modes=default,workers >"$scene-$n.log" 2>&1
  done
done
