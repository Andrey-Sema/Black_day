set -eu
export HOME="$PWD/home"
mkdir -p full
cp run/bench.x86_64 full/engine.x86_64
cp core/bin/libblackday.linux.template_release.x86_64.so full/
godot --headless --path lab --export-pack Linux "$PWD/full/engine.pck" >full-export.log 2>&1
if grep -E "SCRIPT ERROR|Parse Error" full-export.log; then exit 2; fi
for n in 1200 2500 5000 10000;do
    echo "$(date -u) $n"
    full/engine.x86_64 --headless -- --formation=dense --units="$n" --repeat=3 --warmup=12 --ticks=40 --modes=default,p1,p2,p4,p6 >"full-$n.log" 2>&1
    if grep -E "SCRIPT ERROR|ERROR:" "full-$n.log"; then exit 2; fi
    grep -c '^MATRIX_ROW' "full-$n.log"
done
