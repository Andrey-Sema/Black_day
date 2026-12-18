# Storm Breakwater и Last Lock: живой маршал, два пути и проверка квитанции

15 декабря 2026, Linux headless Godot 4.7.2. Сверены игровые исходники и контент #213 `e7a2bae84913158053d11fa91ec7a321c1d9c75c` (tree `b695ded52b1f8e847ae88917cf72edd70eb3d768`), #212 поверх #211. Linux Release .so SHA-256 `141910dc0596e7837f08ae080b3bdec2a271bda3b38bf3f74642f1485222b13e`. Сверху только QA-обвязка #182. [Подробности и хеши](contact_matrix_marshal_delta.json).

В каждой паре один реальный сюжетный профиль; GDScript без C++ моста и живой нативный владелец. Сверены все снимки от t0, 16 полей событий, состояние после Replay и зачёт StoryCodec. Реальный приказ OPEN_GATE №9 на t1 — отдельный вариант, он не заменяет маршрут исходного боя.

| Бой | Без приказов, тики / события | OPEN_GATE №9 на t1, тики / события |
|---|---:|---:|
| Storm Breakwater | 1466 / 1286 | 1452 / 1687 |
| Last Lock | 1693 / 1764 | 1751 / 2487 |

- **Storm:** маршал №13, актёр №73, HP 969. Вошёл в полосу к t1094 с множителем 0.45; восстановлен в ней на t1100; на t1150 за границей x1287.884 с 1.0; на t1200 x1251.264. Два Drill Captain идут со своими свитами.
- **Last Lock:** тот же ID маршала и HP 969, но сухой проход без замедления и два Shield Captain. При Replay t1125 x1307.374/y669.154, в t1325 x1197.014. Это сухой маршрут через переправу, не погружение в воду.
- Во всех вариантах настоящий маршал жив и поражение одинаково; отдельные копии квитанции с чужим ID 16, ложной смертью и ложной победой при живом маршале отклонены. Зачёты и StoryCodec совпали, повторный зачёт отклонён, прежние эффекты после Replay не повторились.
- **8/8 ранних:** Storm №9, 16, 53, 60; Last Lock №9, 16, 51, 62. Каждый приказ проверен из независимого t0 по t5.

## Полная матрица

**31/52** стартов без приказов дошли до одинакового нативного зачёта: 77 795 тиков и 105 435 событий; 21 остальных отклонены до первого тика по `front`. Изменились только Storm Breakwater и Last Lock: 50 строк и все хеши прежних 29 боёв совпали с #211.

```sh
godot --headless --path . -s res://tools/siege_baseline/marshal_contact.gd -- --storm
godot --headless --path . -s res://tools/siege_baseline/marshal_contact.gd -- --storm --gate
godot --headless --path . -s res://tools/siege_baseline/marshal_contact.gd -- --lock
godot --headless --path . -s res://tools/siege_baseline/marshal_contact.gd -- --lock --gate
godot --headless --path . -s res://tools/siege_baseline/opening_gate_matrix.gd -- --marshal-only
for i in 0 1 2 3 4 5; do
  godot --headless --path . -s res://tools/siege_baseline/defense_trials.gd \
    -- --require-linden --shard="$i/6"
done
```

Это проверка поведения, не FPS/рендер. Короткие приказы и принятые строки не равны полной кампании со всеми её днями.
