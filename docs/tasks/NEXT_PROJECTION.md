# Black Day: следующий этап read-side C++ / Godot

**Решение:** не переписывать боевые правила. C++ уже владелец боя; дорого стоит превращение каждого опубликованного кадра обратно в полный объектный мир GDScript. Перевести потребителей на единый неизменяемый пакет отображения и материализовать совместимый старый мир только на границах, где он действительно нужен. Это проект следующего этапа, не выполненная оптимизация.

## 1. Измеренная причина и размер данных

База замеров: W3, 6bd7083, ABI89, одна и та же Linux debug библиотека, Godot 4.7.2 headless, четыре направления в синтетическом Union Siege. По 1200 нативных тиков, 100 прогрев, батч по 20, 55 измеренных jobs. Пики 2588/6088 живых, 0 отклонённых приказов. Профиль без отрисовки, не FPS/VRAM/результат Windows. В актуальном коде проверены те же границы публикации (код пакета 7, соответствующий head 2be5344).

| Среднее за job, мс | 2500 | 6000 |
|---|---:|---:|
| handover = job − сумма native ticks | 16.611 | 29.897 |
| _view.project() целиком | 14.461 (87.1%) | 27.399 (91.6%) |
| Внутри projection: _moves | 7.303 | 14.148 |
| _squads | 2.604 | 4.344 |
| удаление павших | 1.297 | 2.698 |
| _clocks | 1.032 | 2.105 |
| _joins | 0.969 | 2.364 |

Подстроки nested, не складывать с общей projection. W7–W9: локальные варианты dense grid, пропуск равного anchor, guard sweep не доказали полезного ускорения на 6088. Повторять эти микрооптимизации без новой гипотезы не нужно.

Сейчас display_state формирует всегда полные строки actors (23 × float64 = 184 байта), squads (26 × float64 = 208 байт), дополнительно dirty rows и другие таблицы. actor_moves — индекс int32 + 3 Vector2 (28 байт на строку в стандартной сборке Godot float32). Фактические размеры считаем по числу строк, не по RSS/трафику:

| Полезная нагрузка и операции | 2500 | 6000 |
|---|---:|---:|
| Полный actors на пике | 465 KiB | 1094 KiB |
| Полный actors + squads в среднем | 489 KiB | 894 KiB |
| Дополнительно actor_moves в среднем | 61.4 KiB | 115.5 KiB |
| Записи pos/prev_pos/velocity на job | ~6733 | ~12676 |
| Перемещения между grid cells на job | ~869 | ~1718 |

Средний размер squads посчитан по фактическим 16607/30185 строкам за те же 55 jobs; не включает roster, events, orders, shots, C++ промежуточные буферы, COW, объектные ссылки. Это ёмкость payload и счётчики, а не измеренный объём копирования. Два пиковых actors-буфера по ~1.07 MiB — лишь нижняя оценка логических данных, не общая память.

## 2. Где сейчас лишняя работа

- native/src/battle_display.cpp: display_state() собирает полные actors/squads/roster, потом сравнивает их с shown_* для actor_moves/facts/steps/guards, squad_changes и orders_same. Состояние сообщения — отдельный display_events/ack.
- src/sim/siege/siege_publication.gd: проверка generation/tick/version и ширины таблиц, декодирование непрерывного журнала событий.
- src/core/siege_live.gd: present() получает state и events, проверяет through/winner/world identity, вызывает SiegeProjection.project(w), публикует SiegeDisplay, подтверждает события, обновляет applied/совместимый world.tick и published_actors. advance() уже шагает только C++.
- src/core/siege_projection.gd / siege_changes.gd: _joins, _army/full либо delta → тысячи SimUnit записей, SpatialHash moves, SimSquad и очереди. Форт, ресурсы, скрипты и прочие таблицы отдельно. Полный fallback при неподходящем base/serial обязателен.
- src/core/siege_display/siege_display.gd уже умеет неизменяемый shallow-copy state, кадр одного generation и очередь всех событий. Нельзя упростить её до drop-everything: визуальные кадры можно пропускать, сообщения — нет.
- src/view/art/soldier_art.gd:prepare и soldier_stream.gd:prepare_rows уже передают published_actors прямо в NativeSprites.gather_rows. Но группы/модели, wall deck offset, метаданные и запасной renderer берут SimSquad/SimUnit. Здесь не нужен ещё один полный сбор позиций.
- selection.gd, order_gesture.gd, hover_hint.gd, battle_sandbox_input.gd, minimap.gd, squad_tray.gd, range_rings.gd, soldier_attack_art.gd и BattleSnapshot читают мир. Переводить явно, а не тайно оставить старые ссылки на устаревшие координаты.
- SiegeLiveOrders.queue → native.accepts(generation, world.tick+1, packet) → world.queue_command(cmd) с собственной валидацией, точными queued_at/queued_order и коррекцией опоздавшего tick. Вместе с OrderReasons это действующий контракт, его не удалять ради скорости.

## 3. Целевой контракт

BattleReadFrame (название условное) — immutable generation, tick, serial/base, through, winner, полные типизированные actor/squad rows, ID → row index, roster/definition handles и отдельные read-only tables. Переиспользовать существующие SiegePublication/SiegeDisplay и NativeSprites, не заводить второй симулятор. Один принятый кадр для UI/рендера, никаких ссылок на изменяемые native векторы. Удерживаемый кадр никогда не перезаписывается; COW/двойные буферы допускаются только при проверенной жизни SoldierPrefetch и renderer readers. Статические метаданные модели/фракции/радиуса/ID шаблона обновлять при появлении отряда или явно versioned change, не угадывать по ID сцены.

Нативный лёгкий read-side индекс, **не боевой AI/grid**: собирает ID и cell membership в порядке совместимого мира. Графика и hover получают packed row + метаданные; query при равной дистанции возвращает результат старого порядка world.units, а не произвольный порядок bucket. Для резервного GDS восстановление SpatialHash обязано сохранить порядок удаления/добавления: joins → actor_gone → movements; внутри bucket порядок append/erase, также sparse/third-team. Нельзя просто rebuild по финальным позициям: старый fallback и запросы могут получить иной tie-break/детерминизм. При base mismatch повторять семантику нынешней _army (не додумывать пропущенные движения). Пока доказательства нет, старый projection остаётся.

Транзакция candidate frame: проверить widths/ranges/IDs/order/generation/tick/serial/cursor и согласовать с декодированным event batch до публичного commit. Принять в очередь display, подтвердить cursor владельцу; только после успеха обновить видимый committed_frame/applied и служебный tick. При ошибке сохранить последний принятый frame, не рисовать полупакет, не выдавать неподтверждённый tick за подписанный. Повтор/отказ/backpressure и поколение при загрузке проверяются, как сейчас. UI пользуется кадром только между collect/start либо заведомо неизменяемой ссылкой.

Подпись сохранения остаётся SiegeProof.claim() от owner.snapshot() с каноническим generation, проверкой owner tick/winner; display не является подписанным состоянием. Restore воспроизводит исходную карту + точные приказы на C++ и сверяет подпись до принятия. Результат дня — существующий native receipt, без расчёта экономики из картинки. Нативные отказы/rollback orders не прятать. Для строгих require_native сцен прежний явный отказ; в допустимом reserve перед runner.hand_over материализовать тот же совместимый мир последнего принятого кадра, валидировать; если восстановление не удалось — явный стоп/отчёт, а не «успешный C++» из старых координат.

## 4. Два ограниченных пилота

**P1: shadow packed read + grid compatibility.** Ответственные файлы: новый read-view adapter рядом с src/core/siege_display/; отдельный native модуль индекса (не battle rules); тесты и tools. Старый projection пока включён. Проверить ID/row, poses, HP, clocks, grid membership и ordered cells по каждому принятому кадру. Перевести ровно один geometry boundary — Selection.unit_at/units_at и hover (результат ID + read record, прежние BattleSpace прямоугольники, alpha, tie-break, selectable guard) — и одну graphics boundary SoldierStream.prepare_rows (метаданные отрядов, deck offset из строк, прежние SpriteNative buffers, без изменения шейдеров и GPU). Shadow возвращает старый ответ, диагностирует расхождение, затем отдельный opt-in путь. Сопоставить точные picks/hover/drag/hero heal/wall hit, native sprite columns и видимые MultiMesh buffers; shift/queued orders неизменны. Новые кадры и old mirror не расходятся даже при смерти, подъёме/спуске, новых отрядах, overflow события, reset/restore. Gate: 0 расхождений, нет ошибки, измерить overhead sidecar отдельно на 2588/6088. Целевой бюджет sidecar ≤20% старой _moves на сопоставимом тесте — критерий для продолжения, не обещание.

**P2: убрать продублированную actor-motion запись (опт-ин).** Только после P1 и инвентаризации ВСЕХ прямых читателей pos/prev_pos/velocity/rampart_slot/grid. Сохранить старую object shell для остальных полей/отрядов/фортов; позиции и индекс брать из read frame. Старый SpatialHash в shell может отставать, поэтому запрещать доступ без ensure_compatibility_current; на границе приказа (только после collect, до любых cmd.validate/_ways/_refused/world.queue_command), save/review/debug validation и reserve transition восстановить motion и exact bucket order из sidecar. Оригинальная проверка native.accepts + GDS queue и кодировка группы остаются, материализация выполняется один раз на serial для нескольких команд. Не давать старому world попасть в draw/hover/pending orders. Сохранить exact corpse/spawn/removal accounting, actor ID/membership. Если выясняется непреодолимая прямая зависимость или grid порядок не восстановим — выключить эксперимент, не упрощать fallback. Эта граница атакует измеренные 7.303/14.148 ms _moves (44/47% от handover), а не обещает убрать 87–92% сразу. После успешного этапа перевести clocks/facts, затем squad/order query cache (остальная часть projection); поля из world нельзя перестать обновлять до переноса потребителей и теста handover.

Отдельная будущая ABI-оптимизация после пилотов: versioned dirty columns вместо повторов run/still и guard. W8 67 128/130 046 неизменных still_ticks (91/94% строк steps), но это не измеренное ускорение. Не менять signed snapshot или точность позиций; SoA с целочисленными типами только после range/roundtrip. Полные keyframes всё равно доступны для нового reader, gaps, restore и fallback; не повторять полное сборочное состояние на consumer без нужды.

## 5. Единые ворота приёмки и замеры

- Новые тесты: frame stale/gap/repeated/partial invalid/backpressure, ack failure, generations, snapshot referential immutability, join/death, ordered grid, sparse/team, scene transitions и late command/order list; отдельно forced native refusal и reserve at committed tick. На том же input совпадение exact native proof, всех projected actor/squad fields, grid order, order packets/queued_at/queued_order/refusal/drop and settlement; replay/save-load verified. Обязательные существующие test_siege_changes, test_session_publication, test_siege_display_native, test_siege_display, test_selection, test_native_sprites, test_native_soldier_views, test_native_defense_orders, test_order_monkey, test_order_census, test_orders_taken_back, test_reserve_engine, test_cpp_replay и проход всех 12 сцен Act I + CI.
- Повторить tools/bench_native_siege_scale.gd --display --projected-proof на одинаковой ABI/бинарах/машине: 1200 тиков, реальные 2588/6088, 0 drop. A/B ABBA плюс междушаговое чередование двух независимых owners (W9). Полные p50/p95/p99, одинаковые proof, никакого отключения проверок. Снять stage breakdown: state copy/dirty, validation, sidecar, motion materialization, squad, event publish/ack, after_job sprite gather; отдельно main-thread read/command sync count/latency. Порог для P2: воспроизводимое улучшение общей handover на обеих нагрузках, цель ≥20% p50 на 6088, p95 не хуже; latency materialization/command/F9 не прятать. При слабом выигрыше/регрессии — hold.
- Пользовательский Windows F9 при обычных ×1 и одинаковой камере/сцене/количестве солдат, затем Android на совместимом устройстве. Отдельно реальная частота jobs/публикаций, CPU/GPU, render/after_job, FPS/1% lows. Наш headless batch20 не равен одному кадру игры и не измеряет render, главный поток или видеопамять. Согласовать opt-in прежде, чем менять default.

Итог: сначала один read contract для существующих потребителей и точный rehydration, затем убрать именно повторную запись данных, не переписывать бой. Весь выигрыш проверяется, а не складывается из верхних оценок стадий.

## Контроль итогового пакета: ABI89 → ABI91

Два ABBA-цикла на CPU7, одинаковый Godot4.7.2, Linux debug, две официальные библиотеки GCC Ubuntu13.3. A: W3 `6bd7083`, SHA256 `d0d81daf8dde4afbe7442a678caf5c98a229005ae305247facea176a1b7a156c`. B: W8 `38555b8`, native workflow 52140594619, SHA256 `2f8a3166850b2bf2deddb2fc4795a003897b308eacf3d61174457505fc040d4b`. Одинаковые байты `tools/bench_native_siege_scale.gd`, 1200 тиков на размер, warmup100, batch20, `--display --projected-proof`. Все восемь запусков совпали по 26 native и 26 projected контрольным хешам каждый, пикам (2588/6088), событиям и потерям; 0 пропущенных приказов. Это синтетическая осада, не оконный бой.

| Медиана перезапусков p50 / p95, мс | ABI89 → ABI91, 2588 | ABI89 → ABI91, 6088 |
|---|---:|---:|
| Native tick | 2.579/6.040 → 2.677/7.844 | 6.959/22.632 → 7.093/23.496 |
| Handover на batch | 20.203/43.125 → 23.188/48.377 | 51.178/114.779 → 50.718/137.936 |
| Display drain на batch | 0.509/1.346 → 0.465/1.647 | 0.491/2.976 → 0.584/4.258 |

[Сырые квантили восьми запусков, мкс](../performance/core_constructor_abi91_ab.csv). На 6088 медиана близка: +1.9% native tick, −0.9% handover. Некоторые хвосты и меньший размер хуже; нагрузка хоста 8–11 из-за параллельных проверок, времена отдельных контрольных запусков сильно колебались. Суммарное CPU-время соседних пар менялось в обе стороны. Устойчивого крупного ухудшения медианы на 6088 не обнаружили, но и прирост производительности всего пакета не доказан. Следующий шаг — повтор тех же официальных библиотек на свободном хосте; оконный F9 отдельно, без обещаний FPS.

## Пилот 1: экспериментальная неизменяемая геометрия курсора

В рамках существующей публикации C++ подготовлена узкая экспериментальная копия данных для выбора видимого объекта под курсором. Она принимает только соответствующий миру/поколению/тику/серийному номеру принятый кадр, проверяет метаданные и геометрию, не отдаёт изменяемую ссылку на упакованный снимок. При несовместимом снимке, пропуске кадров/смене владельца используется прежний безопасный путь; кнопки/приказы и обязательная проекция мира не переписывались.

Флаги запуска: `--packed-hover-shadow` сравнивает результаты и показывает прежний вариант, `--packed-hover` разрешает экспериментальный вариант при валидном снимке. Оба выключены по умолчанию, shadow приоритетен. 2424 фактических сравнения (включая объекты поля, присоединение/потери, пропуск кадра и резервный путь), 35/35 фокусных проверок. Два ABBA цикла: p50 полного due-hover запроса с подготовкой 3.519→1.803 мс (2588) и 6.345→3.486 мс (6088), одинаковые native/projected контрольные хеши. Вариации загрузки хоста не позволяют обещать улучшение FPS или всей передачи состояния. Пока это пилот чтения, а не отказ от совместимого объектного мира; оконная приёмка отдельно.
