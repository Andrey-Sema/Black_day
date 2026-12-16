Files: src/sim/commands/siege_command.gd, src/sim/siege/siege_orders.gd, src/sim/siege/siege_battle.gd, src/sim/siege/field_works.gd, src/sim/siege/field_wall.gd, src/sim/siege/wall_places.gd, src/ui/order_gesture.gd, src/ui/ui_hints.gd, data/i18n/ru.po, tests/sim/test_field_wall_posts.gd

# Отряды на стенах игрока (0.18.0, плейтест)

> **Сделано в 0.26.2 (Claude), по-другому:** не новым приказом, а тем же `MOUNT`. Каждая стена
> игрока в кольце крепости — два модуля стены с номерами от `FieldRamparts.BASE`
> (`src/sim/siege/field_ramparts.gd`); `WallPlaces` и `WallGarrison` ставят на них отряд, как на
> крепостную стену (4 места на модуль, высота — `field_wall_height` в `data/siege.json`). Клик —
> `SiegePicking.pick_garrison_wall`, снос — `WallGarrison.tear_down`. Тесты —
> `tests/sim/test_field_ramparts.gd`, `tests/unit/test_field_wall_posts.gd`. На прямой
> (не кольцевой) стене стены игрока по-прежнему только пристраиваются к куртине рядами.

## Что видел игрок

«На стены игрока нельзя ставить войско». Стены, которые игрок строит в поле
(`FieldWorks.build_wall`, `FieldWall`), только загораживают путь. Отряд, посланный на такую
стену, на неё не поднимается: приказ `SiegeCommand.Action.MOUNT` понимает только участки
стены крепости (`target` — индекс `SiegeSegment`).

## Что сделать

1. Новый приказ (рядом с `MOUNT` в `SiegeCommand.Action`, в конце перечисления, чтобы не
   сдвинуть старые номера): поднять выбранные отряды на стену игрока, `target` — `FieldWall.id`.
   `validate()` отказывает, если стены нет, она разрушена или отряд — кавалерия/машина
   (те же правила, что у `MOUNT`).
2. Стена «вдоль» (`across == false`) держит отряды так же, как участок крепости: места —
   по `WallPlaces` (длина стены игрока / мест), строй сжат (`spacing_cap`, `file_cap`), лицом
   к врагу (`Vector2.RIGHT` для обороняющихся), `z` — высота стены игрока. Стена «поперёк» —
   одно место, лицом вдоль поля к ближнему краю. Сойти со стены — как с крепостной
   (`dismount`).
3. Разрушили стену игрока — отряды на ней спускаются (как при проломе участка).
4. `OrderGesture`: правый клик по стене игрока с выбранной пехотой/стрелками даёт новый
   приказ (как клик по участку крепости даёт `MOUNT`); подсказка в `UiHints`, строка в
   `data/i18n/ru.po`.
5. Тест `tests/sim/test_field_wall_posts.gd`: два отряда на стене «вдоль» стоят на ней
   (`z > 0`, внутри прямоугольника `works.wall_rect`), не мешают друг другу (разные места),
   стрелки со стены стреляют по врагу; разрушение стены спускает их; `world.validate()` пуст.
6. Детерминизм: никакой случайности вне `SimWorld._rng`, время — тики; новое поле в
   `checksum()` не добавляйте без нужды.
7. Прогоните: `tools/run_tests.sh --jobs=1 --filter=test_field_wall_posts`,
   `--filter=test_wall_places`, `--filter=test_field_works`, `--filter=test_siege`,
   `--filter=test_i18n`.

## В отчёте

Что изменено, результаты тестов, что осталось (например, рисунок бойцов на стене игрока, если
он выглядит не так — опишите).
