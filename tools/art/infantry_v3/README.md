# Пилот солдат v3 (мечник, лучник, сапёр, Эренвальд)

Коренастые пропорции и новые позы поверх рецептов Codex. Черновик: вид не утверждён, в игру не включён.

Рецепты берутся из ветки `art/infantry-factions-wave2` (PR #387), здесь их нет:

```bash
git archive origin/art/infantry-factions-wave2 tools/art/infantry_v2 | tar x -C /tmp/v2 --strip-components=3
blender -b -t 1 -P tools/art/infantry_v3/bake.py -- --type swordsman --source /tmp/v2 --out /tmp/frames --samples 32
python3 tools/art/infantry_v3/pack.py /tmp/frames/erenwald-swordsman --out /tmp/packed
```

Проверено с Blender 4.3.2. Один тип — 144 кадра.
