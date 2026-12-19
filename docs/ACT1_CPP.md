# Акт 1 на C++: цель, мера готовности и правила работы

Решение автора (18.12.2026): бой пишется только на C++. Godot остаётся клиентом: меню, карта,
интерфейс, камера, отрисовка, сюжет в данных. Цель ближайшего этапа — **все 12 сцен 1-го акта
идут на C++-владельце боя от карты до исхода**, чтобы новые механики дальше писались один раз,
на C++. Пока цель не достигнута, игрок получает бету на штатном пути (GDScript + C++-модули).

## Мера готовности: `tools/act1_cpp.gd`

```bash
godot --headless --path . -s res://tools/act1_cpp.gd             # с утренней подготовкой бота
godot --headless --path . -s res://tools/act1_cpp.gd -- --no-prep # авторский старт каждого дня
```

Инструмент проходит каждую сцену акта через кампанию (`StoryProfile.prepare`), все дни и ночные
рейды, и запускает каждый бой через `SimRunner.begin_defense` / `begin_assault`. Сцена готова
(«C++»), когда **каждый** её бой прошёл на C++ до исхода и кампания его приняла. Первая причина
отказа печатается. Проигрыш бота — не ошибка C++, но дни после него не проверены.
Нужна библиотека под свою платформу (`tools/build_native.sh linux`).

Штурм играет бот `tools/act1_assault_bot.gd`. Он отдаёт приказы только через `SimCommand`, как
интерфейс: нанимает отряды на походную казну, посылает таран и орудия к воротам (к целой стене
рядом, если ворота уже разбиты), лестницу — к стене напротив донжона, и раз в 10 с
атакой-движением ведёт всё войско на донжон. Каждый бой штурма дополнительно проверяется: все
тики на C++ без отката, мир проходит `validate`, а новый владелец по записанным приказам
повторяет бой до той же контрольной суммы (путь «Сохранить → Продолжить»). После победы
кампания записывает сцену (`StoryProfile.record_victory`), и каждая следующая сцена
готовится и начинает первый бой. Колонка «Следующая сцена» показывает, допущен ли её первый
бой на C++: для штурма это обязательно, для обороны только печатается (это строка самой
обороны). Сценарий игры по сцене — `tools/act1_play.gd`, тест — `tests/sim/test_act1_assaults.gd`.

**Состояние на 19.12.2026** (`main` с ботом штурма и двумя правками ядра, версия владельца 23;
Linux, ядро собрано здесь же). «Проигрыш» — бот обороны без приказов в бою;
C++ при этом довёл бой до исхода. Строки обороны не менялись с 18.12.2026.

| Сцена | Вид | Дней | С подготовкой бота | Без подготовки (`--no-prep`) |
|---|---|---:|---|---|
| raven_keep | оборона | 3 | отказ в д1 | д1 и ночной рейд на C++, отказ в д2 |
| salt_road | оборона | 5 | отказ в д1 | д1 на C++, проигрыш |
| ridge_pass | штурм | 5 | C++: победа в д1, iron_chapel начинает бой на C++ | то же |
| white_mill | оборона | 5 | отказ в д1 | отказ в д1 |
| iron_chapel | штурм | 5 | C++: победа в д1, watch_ford начинает бой на C++ | то же |
| linden_gate | оборона | 5 | отказ в д1 | д1 на C++, проигрыш |
| watch_ford | штурм | 5 | C++: победа в д2, reed_tower начинает бой на C++ | то же |
| cinder_yard | оборона | 5 | отказ в д1 | д1 на C++, проигрыш |
| reed_tower | штурм | 5 | C++: победа в д3, pale_bridge начинается (её оборона не допущена) | то же |
| pale_bridge | оборона | 5 | отказ в д1 | отказ в д1 |
| bellfoundry | оборона | 10 | отказ в д1 | отказ в д1 |
| oak_barrier | штурм | 5 | C++: победа в д3, silver_march начинает бой на C++ | то же |

**Итог: 5 из 12.** Все пять штурмов берутся ботом на C++ в обоих режимах (утренней подготовки
у штурма нет, поэтому режимы совпадают). Главное узкое место — допуск обороны.
`SiegeLive._defense_day` принимает только сцены из вшитого списка и только если снимок C++
побитово совпал со снимком мира GDScript. Любая покупка утром — и бой уходит на GDScript.

До ветки (18.12.2026) все пять штурмовых строк были «все 5 дней на C++, проигрыш в д5»: бот не
отдавал приказов. С ботом штурм упирался в два отказа ядра, оба исправлены в C++:
- если в 1-й день склад пороха защитников взлетал на воздух, ядро отказывало в допуске 2-го дня
  (Watch Ford, Reed Tower): склад, взорванный в прошлый день, теперь принимается как руины;
- приказ на донжон отряду, который уже стоит на нём, давал нулевое направление, и мир не проходил
  `validate` (Oak Barrier, 2-й день): теперь отряд сохраняет своё направление, как в `FormationPlan.move`.

## Что меняется в приёмке

1. **Готовность = сцена идёт на C++ от карты до исхода** (`act1_cpp.gd`), все приказы
   интерфейса принимаются, «Сохранить → Продолжить» восстанавливает бой на C++.
   Плюс ручная игра автора.
2. **Побитовое совпадение с GDScript — инструмент поиска ошибок, а не условие готовности
   сцены.** GDScript-бой заморожен (см. `docs/NATIVE_FIRST.md`). Сцена готова, когда C++ сам
   себя воспроизводит (повтор → та же контрольная сумма), мир проходит `validate`, исход боя
   правдоподобен и автор доволен игрой.
3. **Допуск по списку сцен и по сверке снимка — временный.** Его не снимают, а заменяют
   допуском по поддержанным возможностям (что сцена использует), а не по имени сцены.

## Порядок работы

Сначала оборона, потому что она блокирует все 7 оборонительных сцен:
1. Raven Keep: допуск после утренних покупок (найм, постройки, ремонт), 2-й и 3-й день.
2. Salt Road, Linden Gate, Cinder Yard: допуск с подготовкой, все дни.
3. White Mill, Pale Bridge, Bellfoundry: первый допуск.
4. ~~Штурмы: победа и переход к следующей сцене на C++~~ — готово 19.12.2026 (бот штурма).
5. Приказы интерфейса в обороне (MOVE/ATTACK/группы/Shift) и «Продолжить» посреди боя.
6. Когда 12/12: C++ для акта 1 по умолчанию без флага; в отладочной сборке отказ C++ —
   явная ошибка, а не тихий откат на GDScript.

## Правила для агентов на этот этап

- Задача, которая не двигает счётчик `act1_cpp.gd` или не закрывает пункт 5–6, не делается.
- **Не делать до 12/12:** оптимизацию отрисовки и кадра, F9, замеры и A/B под Windows,
  новую кампанию из 15 актов. На ПК автора игра идёт 150–250 FPS при тике 2–5 мс из 50.
- Одна сцена или одна механика — одна ветка, слияние в `main` за 1–2 дня. Не больше трёх
  агентов одновременно и не на одних и тех же файлах ядра.
- Не переделывать чужой черновик «узким переносом» на другой базе (так появились дубли
  #283/#286/#287): дорабатывать сам черновик или закрывать его.
- Черновик без движения больше двух дней закрывается.
- После правки ядра — пересобрать библиотеки и прогнать `act1_cpp.gd` до и после; в описании
  PR — строки таблицы, которые изменились.

## Сведение открытых PR (18.12.2026)

Открытых PR было 114. Каждый влит по порядку номеров поверх `main` b22e327.

- **Уже были в `main`** (35): #180, #181, #183, #184, #185, #186, #187, #188, #189, #190, #191, #192, #193, #194, #195, #196, #197, #198, #200, #201, #202, #203, #204, #205, #206, #207, #208, #209, #210, #211, #212, #213, #214, #215, #216. Их можно закрыть.
- **Влиты в `main`** (15, без правок ядра; линтер и полный прогон тестов зелёные): #182, #259, #260, #262, #263, #266, #269, #271, #279, #281, #282, #284, #290, #291, #292.
- **Ветка `claude/affectionate-cray-xjodec`** (43, правят C++-ядро и нативную осаду): #217, #218, #219, #220, #221, #222, #223, #224, #225, #226, #227, #228, #229, #230, #231, #232, #233, #234, #235, #236, #237, #238, #239, #240, #241, #242, #243, #244, #245, #246, #247, #249, #251, #252, #253, #254, #255, #256, #257, #258, #264, #267, #293. Каждый зелёный по отдельности, но вместе они роняют 21 тест, а на `main` эти же 95 тестов нативной обороны проходят. В `main` не влиты.
- **Конфликтуют** (21): #70 `art/expedition-camp-refinement`; #142 `art/elemental-tower-casters`; #177 `claude/siege-display-adapter`; #178 `claude/siege-display-stream`; #248 `perf/wall-shadow-mesh`; #250 `perf/raven-wall-shadow-key`; #261 `perf/field-drift-cull`; #265 `feature/shared-ranged-wall-seats`; #268 `feature/native-shared-ranged-wall-seats`; #270 `feature/native-infirmary-wall-post-dawn`; #272 `feature/shield-break-native-owner-fixture`; #273 `test/native-clinic-recovery-receipt`; #274 `perf/async-render-probe`; #276 `perf/f9-compare-windows`; #280 `feature/native-field-rampart-modules`; #283 `fix/raven-captain-rally-702c`; #285 `feature/native-field-rampart-owner`; #286 `feature/raven-courtyard-orders`; #287 `fix/raven-courtyard-dbf9`; #288 `perf/soldier-regroup-batch`; #289 `perf/soldier-regroup-ahead`. #283, #286 и #287 — повторные «узкие переносы» уже влитых в интеграционную ветку черновиков (#237/#241/#252/#255, #233, #239): одна работа сделана дважды.

Падающие тесты интеграционной ветки (быстрый прогон, Linux, своя сборка ядра):

- `test_session_defense.gd :: test_both_fronts_repeated_purchases_and_reserves  [174.6s]`
- `test_session_defense_cargo.gd :: test_fen_bell_gate_ledger  [136.5s]`
- `test_session_defense_cross.gd :: test_drowned_road_camp_and_shield_pair  [114.1s]`
- `test_session_defense_live_fronts.gd :: test_fen_live_mixed_escorts  [46.1s]`
- `test_session_defense_town.gd :: test_repair_gate_and_carry_courtyard_damage  [36.3s]`
- `test_session_defense_baron.gd :: test_orchard_scene  [11.5s]`
- `test_session_defense_cinder.gd :: test_battle_without_opening_matches_both_purses_and_every_tick  [35.3s]`
- `test_session_defense_live.gd :: test_orchard_live_second_retinue_and_reserve  [11.4s]`
- `test_session_defense_live_fronts.gd :: test_fen_bell_live_palisade_reserve  [27.0s]`
- `test_session_defense_town.gd :: test_market_sabotage_under_normal_rules  [35.3s]`
- `test_session_defense_causeway.gd :: test_causeway_dual_columns_and_settlement  [40.2s]`
- `test_session_defense_iron.gd :: test_oath_plain_pair_does_not_grant_front_admission  [1.2s]`
- `test_session_defense_live.gd :: test_drowned_road_live_pair_and_summon  [22.8s]`
- `test_session_defense_live_fronts.gd :: test_sluice_live_ride_and_restore  [12.1s]`
- `test_session_defense_quay.gd :: test_quay_gate_routed_squads_do_not_contest_the_keep`
- `test_session_defense_baron.gd :: test_baron_day_and_identified_receipt  [46.4s]`
- `test_session_defense_cinder.gd :: test_linden_sapper_continues_until_next_decision_and_settles  [27.6s]`
- `test_session_defense_live_fronts.gd :: test_causeway_live_reserve_before_wheel  [3.4s]`
- `test_session_defense_tide.gd :: test_fen_hold_with_mixed_retinues  [188.8s]`
- `test_session_defense_tide.gd :: test_sluice_wet_ford_and_shield_officer  [127.9s]`
- `test_session_defense_town.gd :: test_staffed_gate_orders_before_fighting_in_the_courtyard  [35.3s]`

Чтобы довести ядро до `main`: выбрать из 43 черновиков те, что нужны 1-му акту (Raven Keep,
Salt Road, Linden Gate, Cinder Yard, White Mill, Pale Bridge, Bellfoundry), сливать их по одному на
свежий `main` с полным прогоном после каждого и чинить первое падение, а не копить.
