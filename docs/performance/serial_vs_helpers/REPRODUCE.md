# Повторить проверку 0/1/2 помощников

Воспроизводимые материалы к [отчёту](README.md). Только временные копии, **не** библиотека для раздачи или изменения установленной игры. Нужны Linux x86-64, Godot 4.7.2 (`godot`), Python 3, SCons 4.11.1, GCC 14.2 и доступ к закреплённому подмодулю. Начать в корне репозитория с этим каталогом. Запускать в одном терминале по очереди. При `ERROR:`, несоответствии `count_checked`, `tick`, численности, состава режимов или хешей остановиться, не включать такой запуск в измерения.

```bash
set -eu
pkg=$PWD/docs/performance/serial_vs_helpers
base=d4f766339d4eb461eb4805cabd39308938de0220
lab=$(mktemp -d)
for tag in base probe lab; do
  git worktree add --detach "$lab/$tag" "$base"
done
cd "$lab"
cp "$pkg/helpers.gd.txt" helpers.gd
cp "$pkg/lanes.gd.txt" lanes.gd
cp "$pkg/kernel.gd.txt" kernel.gd
for tag in base probe lab; do
  XDG_DATA_HOME=$(mktemp -d) godot --headless --path "$tag" --import
done
trial() {
  local tag=$1 name=$2; shift 2
  XDG_DATA_HOME=$(mktemp -d) godot --headless --path "$tag" -s "$PWD/$name.gd" -- "$@"
}
```

Профиль горячих участков только в одноразовой копии `probe`. Этот шаг добавляет временные метки **не в игру**, а в копию для разбора затрат. Не применять к основной рабочей папке.

```bash
touch ALLOW_TEMP_PROBES
(cd probe && python3 "$pkg/probe.py.txt")
trial probe trace5 --sizes=1200 --layouts=ridge,siege,dense,spread
trial probe trace5 --sizes=0 --layouts=ridge --warmup=980
trial base helpers --sizes=1200 --layouts=ridge,siege,dense,spread
```

Нативный опыт в отдельной копии `lab`, для всех режимов **одна и та же** лабораторная библиотека. Версия протокола поставки не менялась: это не релизный патч. `--modes=0,1,2` задаёт число помощников, не общее число исполнителей. Внутри расширения это соответственно режимы 0, 1 и 3 (исходный 2 — адаптивный, здесь не выбирается). Префикс t только для отдельной диагностической серии с замерами внутри C++.

```bash
git -C lab apply --unidiff-zero "$pkg/owner_helpers.diff.txt"
git -C lab submodule update --init native/godot-cpp
(cd lab/native && scons -j6 platform=linux target=template_debug)
sha256sum {base,lab}/bin/libblackday.linux.template_debug.x86_64.so
trial lab lanes --sizes=1200 --layouts=ridge,siege,dense,spread --modes=t0,t1,t2
trial lab lanes --sizes=300 --layouts=ridge --modes=t0,t1,t2
for order in "0 1 2" "1 2 0" "2 0 1"; do
  for mode in $order; do
    trial lab lanes --modes="$mode"
    trial lab lanes --sizes=0 --layouts=ridge --warmup=980 --modes="$mode"
  done
done
trial lab kernel
for mode in orig 0 1 2; do
  if [ "$mode" = orig ]; then tag=base; use=0; else tag=lab; use=$mode; fi
  trial "$tag" lanes --modes="$use" --proof
  trial "$tag" lanes --modes="$use" --proof --sizes=0 --layouts=ridge --warmup=980
done
trial lab lanes --modes=script --sizes=1200 --proof
for mode in 0 1 2 2 1 0; do
  trial lab lanes --modes="$mode" --sizes=1200 --layouts=ridge,siege,dense --ticks=600
done
```

Сравнивать строки `HELPERS`, а тест сырых буферов должен вывести `KERNEL_OK`. В `kernel_times.csv` длительности в наносекундах. В остальных CSV с таймингами — микросекунды за тик. В `phase_totals.json` раздел `split` содержит суммы за `samples` измеряемых тиков (без прогрева), а `step`, `units`, `movement` — статистику одного тика. `*_blocked` — возвраты false, не показатель застревания. В `proof.csv` строка `orig` означает исходную библиотеку без изменения ядра, `script` — отключённый NativeBridge. Параметр `--seed` у стенда относится к Ridge; в остальных сценах фиксированный seed 71. По завершении убрать только свои временные деревья через `git worktree remove` из исходного репозитория.
