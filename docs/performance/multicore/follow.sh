set -eu
export HOME="$PWD/home"
date -u
cat /sys/fs/cgroup/cpu.stat >cpu-before
python affinity.py >aff.log
cat /sys/fs/cgroup/cpu.stat >cpu-after
date -u
python jobs.py >jobs.log
date -u
for n in 1200 2500 5000 10000;do
    full/engine.x86_64 --headless -- --formation=ridge --units="$n" --warmup=12 --repeat=1 --ticks=40 --mode=default >"director-$n.log" 2>&1
    grep -c '^MATRIX_ROW' "director-$n.log"
done
date -u
