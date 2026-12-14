set -eu
export HOME="$PWD/home"
cp run/bench.x86_64 run/trace.x86_64
godot --headless --path lab --export-pack Linux "$PWD/run/trace.pck" >trace-export.log 2>&1
for scene in dense ridge; do
  for n in 1200 2500 5000 10000; do
    echo "$(date -u) $scene $n"
    export TRACE_FILE="$PWD/$scene-$n.bin"
    timeout 150 run/trace.x86_64 --headless -- --formation="$scene" --units="$n" --repeat=1 --warmup=12 --ticks=40 --mode=default >"trace-$scene-$n.log" 2>&1
    grep '^SHADOW ' "trace-$scene-$n.log"
  done
done
