set -eu
export HOME="$PWD/home"
cp full/engine.x86_64 full/morale.x86_64
godot --headless --path lab --export-pack Linux "$PWD/full/morale.pck" >morale-export.log 2>&1
if grep -E 'SCRIPT ERROR|Parse Error' morale-export.log; then exit 2; fi
for n in 1200 2500 5000 10000;do
    echo "$(date -u) $n"
    full/morale.x86_64 --headless -- --formation=ridge --units="$n" --warmup=12 --repeat=2 --ticks=40 --modes=default,grid >"grid-$n.log" 2>&1
    if grep -E "SCRIPT ERROR|ERROR:" "grid-$n.log"; then exit 2; fi
    grep -c '^MATRIX_ROW' "grid-$n.log"
done
