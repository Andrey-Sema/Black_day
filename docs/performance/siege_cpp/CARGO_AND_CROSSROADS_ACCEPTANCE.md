# Cargo Wall и Tarn Crossroads: выход из полосы после восстановления

15 декабря 2026, Linux headless Godot 4.7.2. Сверены исходники и контент #211 `8c6ee40e390123e02852a3727cbdec0ffc1dc29d` (tree `8ea9ca3d9bed6d1016da62627cac94fa9abb9b15`), #210 поверх #209. Linux Release .so SHA-256 `8a1f662abac274d3c7292d0e9c97dfbb4459662d8232aebba17bdbe770946708`. Сверху только QA-обвязка #182. [Артефакты и хеши](contact_matrix_palisade_delta.json).

На обеих картах из подлинных StoryCodec сравниваются GDScript без native bridge и живой C++: каждый снимок, события по 16 полям и итог кампании. Replay на t700 восстанавливает живой бой в пределах полосы, наблюдаемый актёр после этого продолжает движение. Отдельный вариант с приказом не объявляется тем же маршрутом бойца.

| Карта | Без приказов, тики / события | Один OPEN_GATE на t1, тики / события |
|---|---:|---:|
| Cargo Wall | 1434 / 1195 | №9, 1404 / 1558 |
| Tarn Crossroads | 1811 / 2506 | №16, 1643 / 1882 |

- **Cargo Wall, актёр №151:** t690 внутри полосы, HP 365, множитель скорости 0.45. При Replay t700 он внутри с тем же множителем, t737 вышел при x1286.949, HP 361, скорость 1.0; к t800 x1197.670, HP 355.
- **Tarn Crossroads, актёр №107:** t674 внутри, HP 369, множитель 0.45. При Replay t700 остаётся 0.45, t711 вышел при x1287.500, HP 341, скорость 1.0; к t800 x1155.592, HP 316. В обоих боях лагерь принят с 225 HP; копии с -1 и 226 отвергнуты, не влияя на финал.
- Во всех четырёх боях прежние эффекты не повторены, проигрыш и StoryCodec одинаковы, повторный зачёт отклонён. В вариантах с воротами журнал сохранил ровно один выполненный приказ.
- **7/7 ранних:** Cargo №9, 16, 53, 60; Crossroads №16, 51, 62 (№9 уже открыты). Это разные входы t0, каждый до t5.

## Полная матрица

**29/52** нативных стартов без приказов: 74 636 тиков / 102 385 событий до одинакового зачёта. 23 остальных сценариев отклонены до первого тика по `front`. От #209 не изменились 50 строк и все хеши прежних 27 боёв; добавились Tarn Crossroads (1811/2506) и Cargo Wall (1434/1195).

```sh
godot --headless --path . -s res://tools/siege_baseline/palisade_contact.gd -- --cargo
godot --headless --path . -s res://tools/siege_baseline/palisade_contact.gd -- --cargo --gate
godot --headless --path . -s res://tools/siege_baseline/palisade_contact.gd -- --cross
godot --headless --path . -s res://tools/siege_baseline/palisade_contact.gd -- --cross --gate
godot --headless --path . -s res://tools/siege_baseline/opening_gate_matrix.gd -- --palisade-only
for i in 0 1 2 3 4 5; do
  godot --headless --path . -s res://tools/siege_baseline/defense_trials.gd \
    -- --require-linden --shard="$i/6"
done
```

Это тест поведения, не оценка FPS или аппаратного рендера. Строгие отказы не считаются поддержкой.
