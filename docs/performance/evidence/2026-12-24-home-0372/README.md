# F9: White Mill, 24.12.2026 — Windows Release 0.37.2

Пять свежих отчётов пользователя с домашнего ПК, время Киев (UTC+02). Исходные файлы не изменены; для публичной копии заменён только абсолютный префикс домашнего каталога на `<USER_HOME>`. Gzip/base64 flight payload и полное replay совпадают точно; sidecar TXT сохранён побайтно. Это диагностика, не исправление и не замер 0.37.3.

## Сборка и условия

- Build 0.37.2, commit `066892d823372aad58c8c844d1b7fabbb0a15e8b`, Godot 4.7.2 official, Windows Release (debug=false), NativeSiegeSession built/expected ABI 77/77; DLL SHA256 `eb197c1f553b659e84e0bc7aadb2c4759da604afc1f29bf256234f33d4c07125`.
- Ryzen 5 7500F / RX 9070 XT, 2560×1440, 200 Hz, OpenGL Compatibility, VSync off, детали земли 1.0; в подготовке/после боя ограничение кадров 30, в активном бою лимит 0. Камера двигалась; часть окон включает паузу/утро/ночь. Не A/B тест.
- White Mill: day 1 seed 1959, 160/29 при начале боя, owner accepted за 29 ms; day 2 seed 2096, 278/51 при начале, owner accepted за 35 ms. Реальный бой C++ (separation/soldiers/target_search). Пиковые live units 561, не запрошенные 1200–2500.
- В отчёте 18:24 и 18:47 актуальный контекст вне активного боя: "the campaign is in another phase", 0 ticks в текущей фазе. Это не отказ запуска боя. У 18:40 owner running, 1578 native ticks из 1578 наблюдаемых. F9 comparison revision=unstamped при отдельно присутствующем точном build_commit; comparison battle=commander_assault, actual simulation=defense. Исправить разметку сравнения отдельно, не интерпретировать как отказ C++.
- `report_...t1270` обозначает момент запроса F9; последующий снимок доходит до tick1578, post_complete=true. В этом же отчёте есть события после F9. Последний отчёт уже night, его replay.commands пуст, но flight ring содержит последние события боя. Данные не дают полного replay до тика 4030.

## Производительность

Сравнивать нужно не смешанное пятиминутное среднее, а только samples: mode=mode_end=defense, mixed=false, speed=speed_end=1, ticks>0. FPS = sum(frames)*1000/sum(duration_ms), tick time — взвешивание по ticks. Последние две выборки частично относятся к одному бою; не складывать их. max_units — peak samples, drawn_positions — видимая часть. Показатели p95/p99 ниже — максимум отдельных односекундных окон, НЕ общий перцентиль. Flight downsample (stride 2/4) может включать паузу, поэтому не подменяет чистый замер.

| F9 | Mixed FPS | Active x1 FPS | Active seconds | Peak live | Peak drawn | Ticks | Tick ms weighted | Tick rate | Dropped | Worst active frame | Worst one-second p95 / p99 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 18:24:48 preparation | 416.32 | n/a | 0 | 160 prep | n/a | 0 | n/a | n/a | 0 | n/a | n/a |
| 18:40:40 defense d2 | 251.78 | 343.62 | 76.67 | 561 | 390 | 1533 | 0.200 | 20.00 | 0 | 22.668 ms | 11.083 / 11.697 ms |
| 18:47:22 night after d2 | 152.26 | 385.08 | 70.09 | 455 | 386 | 1402 | 0.252 | 20.00 | 0 | 30.292 ms | 7.897 / 9.456 ms |

GPU average 1.10/1.13/1.14 ms across reports, CPU render 0.89/1.02/1.05 ms; report 18:40 handover avg 1.12 ms, 18:47 1.54 ms. Peak measured Godot renderer VRAM 1,643,103,901 B (~1.53 GiB) and process working set peak 820,383,744 B (~782 MiB). Native active sections maintain 20 Hz with zero dropped ticks, backlog max 1 in battle; 940/1383 held frames in filtered windows, not dropped ticks. GPU is not the obvious sustained bottleneck.

Rare hitches: 18:24 menu max 2859.345 ms (GPU max sample 2125.15 ms), map 565.72 ms; preparation max 95.892 ms (sprites 60.572 ms, campaign 19.396 ms). 18:40 battle entry first native tick 227.469 ms (sprites 219.125 ms; native step 0.243 ms, renderer GPU 1.171 ms). Just before entry 80.497 ms, campaign 60.247 ms. 18:47 move to night frame 82.128 ms, campaign 48.515 ms. These are actual transition hitches, not evidence that the core tick is slow. Profile cold sprite creation/texture cache and world rebuilding first. Avoid adding performance changes based on mixed report or interpreting 30 FPS in pause/night as regression.

## Six rejected orders in White Mill d2 (generation 245, seed 2096)

Extracted actual `command` events from compressed flight payload, not guessed from log text. Five `siege.operation=5` ([ATTACK_ENGINE, exact build](https://github.com/Andrey-Sema/Black_day/blob/066892d823372aad58c8c844d1b7fabbb0a15e8b/src/sim/commands/siege_command.gd#L6-L13)), one move.

| Requested tick | Command | Target | Selection | Finding |
|---:|---|---|---|---|
| 362 | ATTACK_ENGINE | machine 2 | 39,40,41,42,43 | multi-squad bridge absent |
| 412 | ATTACK_ENGINE | machine 2 | 37,39,40,41,42,43,49,51 | multi-squad bridge absent |
| 1114 | MOVE | (2149.60913085938,1704.44116210938) | 12 | single move, unconfirmed exact predicate |
| 3787 | ATTACK_ENGINE | machine 15 | 21 | single machine attack, unconfirmed exact predicate |
| 3948 | ATTACK_ENGINE | machine 15 | 21 | repeated |
| 4030 | ATTACK_ENGINE | machine 15 | 23 | repeated, another squad |

Confirmed static contract: [SiegeLiveOrders._defense](https://github.com/Andrey-Sema/Black_day/blob/066892d823372aad58c8c844d1b7fabbb0a15e8b/src/core/siege_live_orders.gd#L49-L98) only emits C.DEFENDER_ENGINE for ATTACK_ENGINE with exactly one squad; there is no group path. Multi-target AttackCommand for enemy squads IS supported and was queued. Even if earlier validation also rejects a particular group, no legal multi-squad ATTACK_ENGINE can encode a packet in this revision. Exact main 0.37.3 only changes wall shadows, not this file.

Positive control (same battle): single squad 12 attack machine 18 at tick1044 queued, then movement at1114 rejected, single attack machine14 at1122 queued. Five normal group attack commands queued before F9, two after. Later commands machine15 rejected for #21/#23; [C++ defense_engine_allowed](https://github.com/Andrey-Sema/Black_day/blob/066892d823372aad58c8c844d1b7fabbb0a15e8b/native/src/battle_defense_orders.cpp#L258-L305) restricts artillery to hero/cavalry on compatible exterior, checks machine live, ladder/section and squad conditions. Exact machine kind/state and unit positions at rejection are not logged; no assertion of which predicate failed (or whether validate/encode rejected first). MOVE uses LINE_MOVE for fractional formation destination and [encode](https://github.com/Andrey-Sema/Black_day/blob/066892d823372aad58c8c844d1b7fabbb0a15e8b/src/core/siege_live_orders.gd#L169-L190) validates next tick/world first; exact reason not recorded. Do not equate machine ID to a type or runtime squad ID to roster index without replay.

Other refusals in text log: two morning post clicks at 18:21:57 (Test mode +5000) and stock powder at night (Storage is full). Distinct campaign orders, not the six rejected native battle commands.

### Recommended fixes for Claude (not implemented here)
1. Reproduce group machine attack 362/412 in a real owner fixture. Add group command/packet contract with per-squad eligible handling and clear UI feedback; regression red before green after. Decide whether group partially accepts or atomically rejects; show reason, don't silently drop eligible units.
2. Retain structured per-order rejection stage and reason (validate / bridge_encode / native_allow) in F9, plus actual target machine type/hp/phase/section and relevant per-squad state. Reproduce single machine 15 and movement 1114 from the saved dawn and feasible recorded orders. Don't weaken legitimate constraints blindly. 
3. Profile first native tick sprite cold start and campaign reconstruction; keep graphics/perf and core order changes separate. This PR only adds diagnostics.

## Provenance

Original local JSON SHA256 → public copy SHA256 (only path prefix replaced):
- 18:24:48 `4170e4415c03f38c4a8c4643c332cf1ac3c432b49a33ab12eb47283b1b55905d` → `2103d9f75ac2bfea49715132f102c87d2dff1e6a7ddaca9da3ff278ab52bcfe9`
- 18:40:40 `f1638505a2e61e30f51708360fb8a9dad577f0ab982bb42f44aeb748c6bb42fe` → `a9db7e7b5ab2b3e764b16458f8afe8c76b128e5b842489651b22f71e2fdea00c`
- 18:47:22 `36fdb8418770c0177d74ec3fd586cf3fc1e267bfbd1e3238de59d3f4ff409acd` → `3b53bfb84ab6e1fc3b5c3df7f3069fc3ad035a1cda4b401794be36fac6280bbb`

Same PC and release before 0.37.3 installation. Compare only matching conditions, not different camera/units/time windows.

## Дополнение 18:52:29 — воспроизводимая просадка при укреплении ночью

Четвёртый F9 (White Mill, ночь дня 2, seed 2096, tick 0, 150 live). Среднее смешанного окна (вся ночь) 197.16 FPS, GPU 1.17 ms, CPU render 1.08 ms; 30 FPS в idle ограничены настройкой контекста. В 300-секундном окне 7 кадров >100 ms, worst 108.651 ms; они раньше, чем подробное flight окно, поэтому точная атрибуция этих семи по flight не доказана. В детальном захвате frame_stride=1, 21,207 кадров, 121 transition (42 campaign, 79 fortify), post_complete=true.

**79/79** переходов `fortify` в flight совпали с новым world generation (старый +1) и ближайшим максимальным кадром в следующие 150 ms. Все 79 кадров >33 ms. Средний 55.250 ms (эквивалент ~18.1 FPS на affected frames), максимальный 60.919 ms, средняя campaign stage 31.613 ms, средняя viewport GPU 1.187 ms. Это не средняя кадровая частота минутного окна. Полный перечень совпадений `night_fortify_frames.csv`.

| Generation | Frame ms | Campaign ms | To pre-draw ms | GPU ms | Draw calls |
|---:|---:|---:|---:|---:|---:|
| 414 | 60.919 | 34.496 | 16.676 | 1.248 | 883 |
| 402 | 59.678 | 34.418 | 16.044 | 1.234 | 774 |
| 403 | 59.304 | 34.390 | 15.903 | 1.219 | 779 |
| 413 | 59.022 | 33.131 | 16.254 | 1.250 | 874 |
| 415 | 59.015 | 33.108 | 16.357 | 1.817 | 892 |

**Подтверждённый источник по коду 066892d.** [BattleSandbox._process_siege_requests](https://github.com/Andrey-Sema/Black_day/blob/066892d823372aad58c8c844d1b7fabbb0a15e8b/src/view/battle_sandbox.gd#L675-L679) после успешного flush вызывает `_story.sync`, выставляет keep_view и вызывает `_rebuild(FORTIFY)`. [BattleSession._rebuild](https://github.com/Andrey-Sema/Black_day/blob/066892d823372aad58c8c844d1b7fabbb0a15e8b/src/view/battle_session.gd#L223-L237) вызывает полное `_open_scenario()`; [BattleSandbox._open_scenario](https://github.com/Andrey-Sema/Black_day/blob/066892d823372aad58c8c844d1b7fabbb0a15e8b/src/view/battle_sandbox.gd#L160-L240) заново создаёт `world = BattleSetup.from_replay`, Selection, новый runner, бинды панелей и [сбрасывает feedback/voice/soldiers](https://github.com/Andrey-Sema/Black_day/blob/066892d823372aad58c8c844d1b7fabbb0a15e8b/src/view/battle_sandbox.gd#L260-L282). Это полное перестроение при каждом успешном пакетном укреплении, а не GPU/core tick; native_live=false, zero observed battle ticks. Нагрузка растёт вместе с количеством объектов и вызовов отрисовки, но не доказан конкретный вид укрепления в каждой операции (event generic fortify, field list отсутствует).

**Приоритет исправления:** в phase MORNING/NIGHT обновлять изменившиеся записи CampaignFort/постройки/башни/HP/деньги и соответствующие визуальные объекты инкрементально, сохранять камеру, выделение и группы; без пересоздания SimWorld/runner и без сброса старых спрайтов на каждый клик. Не делать лишнее преобразование на отклонённых действиях; при большом изменении/действительном переходе фазы оставить полный rebuild. Предварительно замерить `_bind_campaign`, BattleSetup.from_replay, HUD/caches отдельно; тест паритета экономического результата и расположения при серии 79 действий, тест генерации и отсутствие ненужного rebuild; повторить реальные F9 на том же ПК и зуме. Код не исправлялся в диагностическом PR.

Исходный JSON 49865027558825c58029161abd515f8e199ad4f27ab1339965769decaee5c4d0 → публичная копия 3f5da88b6b795f9c17a8815c6d39e8401f29966ed642addad061e9c640a7ae00; payload/replay exact, только локальный путь обезличен.

## Дополнение 18:57:45 — реальный отказ C++ на третьем дне

Пятый F9, White Mill day 3 seed 2233, build 0.37.2 / ABI77. После подготовки: 351 наш боец, 66 отрядов, 21 здание, 3 wall towers, 38 field towers, 0 traps. В 18:55:27 **бой не допущен в native owner**:

```
white_mill day 3 ASSAULT battle, seed 2233: 351 men in 66 squads against 0, 21 buildings, 3 wall towers, 38 field towers, 0 field traps; C++ REFUSED: the owner's admission checks refused this battle: the day's rules (Defense.configuration) < the owner did not start: battle_riders.cpp:58 < battle_riders.cpp:44 < battle_riders.cpp:58 < battle_events.cpp:45 < battle_events.cpp:45 < battle_events.cpp:48 < battle_events.cpp:48 < battle_events.cpp:48
```

В F9 flight 19,505 sampled frames с tick>0, native_live=0 во всех. Бой дошёл до исхода через GDScript, в 18:57:33 advance day 4. Это **не** предбоевой status "campaign is in another phase". День 2 ранее C++ accepted, день 3 отказался. [Defense.configuration](https://github.com/Andrey-Sema/Black_day/blob/066892d823372aad58c8c844d1b7fabbb0a15e8b/src/sim/siege/siege_session_defense.gd#L19-L121) содержит несколько проверок правил; точное первое отказавшее поле не установлено. Строки [battle_riders.cpp 44 и 58](https://github.com/Andrey-Sema/Black_day/blob/066892d823372aad58c8c844d1b7fabbb0a15e8b/native/src/battle_riders.cpp#L37-L58) — обычные отрицательные ответы eligibility brace/regroup, [battle_events.cpp 45 и 48](https://github.com/Andrey-Sema/Black_day/blob/066892d823372aad58c8c844d1b7fabbb0a15e8b/native/src/battle_events.cpp#L45-L52) — обычный no-hit projectile wall crossing. Они не являются установленной причиной отказа допуска; возможен накопленный/stale trace обычных проверок. Не менять их для счётчика. Нужен чистый first-failed predicate в admission, лог перед begin, фикстура точного утра. F9 replay.setup имеет mission white_mill day3, gold18376 (перед day4 advance); проверьте, является ли это послебоевым состоянием, прежде чем использовать в качестве фикстуры утра. В логах и предыдущем F9 есть история подготовки.

| Owner | Speed | Active measured seconds | FPS | Peak live | Tick ms | Ticks/s | Dropped |
|---|---:|---:|---:|---:|---:|---:|---:|
| GDScript day3 | ×1 | 34.06 | 374.95 | 539 | 8.622 | 20.00 | 0 |
| GDScript day3 | ×2 | 82.19 | 318.21 | 545 | 8.502 | 40.09 | 0 |

Смешанное среднее 239.14 FPS, GPU 1.16 ms. В чистом ×1 681 ticks, 3199 held frames, peak drawn386, max frame46.106 ms, worst per-second p95/p99 8.342/9.470. Не сравнивать напрямую с day2 C++ как A/B: другая армия, геометрия, волны. Однако **C++ отказ принципиален**, даже если FPS визуально высок. Моменты выхода из дня и advance вызывают 86.477/90.815 ms, campaign41.087/51.583 ms; GPU1.03/1.152 ms. В бою отдельный 46.106 ms (sprites38.177 ms, tick924, 458 live).

Положительный контроль для предыдущих отказов: в GDScript day3 приняты четыре multi-squad ATTACK_ENGINE (machine 1 tick3549, 3 tick3774, 2 tick3881, 5 tick3980); все семь command events queued, отклонённых в этом ring нет. Это подтверждает поддержку групповых атак машин в GDScript и разницу с native bridge day2, но не доказывает одинаковую доступность конкретной машины и отрядов.

Исходный JSON SHA256 `890f1cda5b46d98016820154f10d39d98894f383ebc0179f3f75b5a31baa9b1c` → публичная копия `f65b75a1e8ba7772f1daddb1ac631e334ba6992d5e629175592c7f4a94eb517e`; replay и flight exact. В этом же PR, никаких изменений игрового кода.
