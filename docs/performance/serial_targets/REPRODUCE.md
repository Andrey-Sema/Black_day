## Повторение в одноразовом стенде

Нужны Godot 4.7.2 с командой `godot`, Linux x86-64, Python 3, SCons 4.11.1, GCC 14.2 и доступ к закреплённому подмодулю. Из корня репозитория с **этим** каталогом подготовить четыре одноразовых копии базы. Файлы с расширением `.txt` намеренно не являются рабочими модулями движка. Нельзя патчить установленную игру или каталог основной работы. При ошибке компиляции, `ERROR:`, пропуске библиотеки/режима или расхождении численности — остановиться.

```bash
set -eu
pkg=$PWD/docs/performance/serial_targets
base=68d158da492c6d0dcba869c46a528817601670f4
lab=$(mktemp -d)
for tag in A B C D; do
  git worktree add --detach "$lab/$tag" "$base"
done
cd "$lab"
cp "$pkg/runner.gd.txt" serial.gd
cp "$pkg/grid_check.gd.txt" edges.gd
git -C B apply --unidiff-zero "$pkg/gdscript.diff.txt"
git -C C apply --unidiff-zero "$pkg/native.diff.txt"
git -C C submodule update --init native/godot-cpp
(cd C/native && scons -j6 platform=linux target=template_debug)
lib=bin/libblackday.linux.template_debug.x86_64.so
cp "C/$lib" "D/$lib"
sha256sum {A,B,D,C}/"$lib"
for tag in A B D C; do
  XDG_DATA_HOME=$(mktemp -d) godot --headless --path "$tag" --import
done
trial() {
  local tag=$1 name=$2; shift 2
  XDG_DATA_HOME=$(mktemp -d) godot --headless --path "$tag" -s "$PWD/$name.gd" -- "$@"
}
trial C edges
for tag in A B B A A B D C C D D C; do
  trial "$tag" serial
  trial "$tag" serial --sizes=0 --layouts=ridge --warmup=980
done
for tag in A B C; do
  trial "$tag" serial --proof
  trial "$tag" serial --sizes=0 --layouts=ridge --warmup=980 --proof
done
trial C serial --proof --sizes=1200 --layouts=ridge,siege --modes=script,verify
for tag in A B B A D C C D; do
  trial "$tag" serial --sizes=1200 --layouts=ridge --ticks=600
done
XDG_DATA_HOME=$(mktemp -d) godot --headless --path A \
  -s res://tools/profile_story_assault.gd -- --units=1200 \
  --modes=default,native,script --warmup=40 --ticks=200 --seed=71 --repeats=3
```

Сравнивать строки `SERIAL` и `ASSAULT_PERF`. Штатный стенд называет режим зеркала `native`, внешний — `mirror`. У внешнего параметр seed меняет только Ridge; остальные сцены фиксированы на 71. Воспроизведение диагностических срезов — **строго после чистых замеров** или в других временных копиях. Обёртки `Time` намеренно отсутствуют в коде игры. Не запускать линтер/тесты исходника с установленными временными обёртками.

```bash
# Still inside the throwaway lab, with trial() defined as above.
touch ALLOW_TEMP_PROBES
for tag in A B D C; do
  (cd "$tag" && python3 "$pkg/probe.py.txt")
  if [ "$tag" = A ]; then
    trial A trace4 --sizes=1200 --layouts=ridge --modes=default,mirror
    trial A trace4 --sizes=1200 --layouts=dense,spread,siege
  else
    trial "$tag" trace4 --sizes=1200 --layouts=ridge,siege
  fi
done
```

В `phase_totals.json` ключи `trace-ridge` и `trace-other` — A. Значения `*_us` — суммарные микросекунды за `samples` тиков измерения (не прогрева), остальные — счётчики; `*_blocked` означает возврат false, в частности для `slot` это ещё не достигнутое место, а не обязательно застревание. `bridge_us` включает вызов и получение маски; обновления занятости по ходу шага уже учтены в целом тике, не в этом интервале. После проверки удалить только свои одноразовые рабочие деревья через `git worktree remove` из исходного репозитория.
