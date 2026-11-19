# Black Day

2D-стратегия обороны крепости в духе XVI века: пики и аркебузы, осадные машины, маги и
фэнтези-угрозы. Удержи замок день за днём. Движок — Godot 4.7, язык — GDScript.

## Запуск
1. Скачай [Godot 4.7](https://godotengine.org/download) (обычная версия, не .NET).
2. Открой Godot → **Import** → выбери файл `project.godot` из этой папки.
3. Нажми **F5**. Откроется песочница боя (пока юниты — цветные круги).

**Управление в песочнице:** ЛКМ с протяжкой — выделить синих · ПКМ — приказ движения ·
Пробел — пауза · 1/2/3 — скорость · R — новый бой · WASD/стрелки — камера · колесо — зум ·
F3 — отладочная информация.

## Для разработки
```bash
tools/run_tests.sh      # все тесты (без окна)
tools/lint.sh           # стиль кода (pip install "gdtoolkit==4.*")
godot --headless -s res://tools/profile_sim.gd -- --units=300     # производительность
godot --headless -s res://tools/balance_matrix.gd -- --seeds=3    # матрица баланса
```

## Документы
- [Дорожная карта](docs/ROADMAP.md) — 12 этапов до релиза
- [Дизайн-документ](docs/GDD.md)
- [Архитектура](docs/ARCHITECTURE.md) · [Стиль кода](docs/CODE_STYLE.md)
- [Качество и защита от багов](docs/QUALITY.md) · [Баланс](docs/BALANCE.md)
- [Арт-бриф вертикального среза](docs/art/ART_BRIEF_vertical_slice.md)
- [Источники](docs/SOURCES.md)
- [Правила для ИИ-агентов](AGENTS.md)
