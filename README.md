# Black Day

2D-стратегия обороны крепости в духе XVI века: пики и аркебузы, осадные машины, маги и
фэнтези-угрозы. Удержи замок день за днём. Движок — Godot 4.7, язык — GDScript.

## Запуск
1. Скачай [Godot 4.7](https://godotengine.org/download) (обычная версия, не .NET).
2. Открой Godot → **Import** → выбери файл `project.godot` из этой папки.
3. Нажми **F5**. Откроется песочница боя (пока бойцы — цветные круги; белая точка — стрелок,
   светлая полоса — пика, белая обводка — пики в упоре, вспышки — натиск и упор).

**Управление в песочнице:** ЛКМ (клик или рамка) — выделить синие отряды · ПКМ — приказ
движения (несколько отрядов встают линией) ·
Пробел — пауза · 1/2/3 — скорость · R — новый бой · WASD/стрелки — камера · колесо — зум ·
F3 — отладочная информация · F9 — сохранить баг-репорт.

Логи: `%APPDATA%/Godot/app_userdata/Black Day/logs/` (Windows) или
`~/.local/share/godot/app_userdata/Black Day/logs/` (Linux); баг-репорты — в соседней папке
`reports/`.

## Для разработки
```bash
tools/run_tests.sh      # все тесты (без окна)
tools/lint.sh           # стиль кода (pip install "gdtoolkit==4.*")
godot --headless -s res://tools/profile_sim.gd -- --units=300     # производительность
godot --headless -s res://tools/profile_phases.gd -- --units=300  # по фазам тика
godot --headless -s res://tools/balance_matrix.gd -- --seeds=3    # матрица баланса
godot --headless -s res://tools/replay_run.gd -- --file=<report.json>  # воспроизвести баг
```

## Документы
- [Дорожная карта](docs/ROADMAP.md) — 12 этапов до релиза
- [Дизайн-документ](docs/GDD.md)
- [Архитектура](docs/ARCHITECTURE.md) · [Стиль кода](docs/CODE_STYLE.md)
- [Качество и защита от багов](docs/QUALITY.md) · [Баланс](docs/BALANCE.md)
- [Арт-бриф вертикального среза](docs/art/ART_BRIEF_vertical_slice.md)
- [Источники](docs/SOURCES.md)
- [Правила для ИИ-агентов](AGENTS.md)
