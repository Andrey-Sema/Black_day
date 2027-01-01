# P6. Расширенная дорога (эксперимент)

Отдельный экспериментальный вход и слот, 10 узлов, 10 дорожных связей, 7 пробных операций. Не подменяет 5-узловой P5 и обычную кампанию. Новый граф не загружается как старый слот. Сюжетные имена остаются описательными, не утверждают новые события канона. В первом замороженном кандидате две дороги: 2280 / 2700 минут **переходов**, 5 / 4 известных боя соответственно; время тактических решений и реальные потери не обещаются заранее.

- Север: разбойники (rout), речная застава, штурм гряды (assault, штатный C++), каменоломня, последний рубеж.
- Юг: сопровождение обоза (convoy escort, **не нападение на чужой караван**), мельничная развилка/встреча/погоня, оборона берега, каменоломня, последний рубеж.
- Место временного платного пополнения у развилки: пустой счёт, нет дополнительных доходов, бесплатных людей или склада; применяется уже существующая цена набора. Одно расширение структурного лимита 3→4 подтверждённых мест пополнения, пятый/дубликат отвергается. Это экспериментальное владение/управление только для допущенного пункта, не сюжетный титул.
- Риск 5+3, точная цена отступления до подтверждения. Во время прохождения нет автоматического стратегического золота от тактических начислений; временные наёмники расходятся.

## Проблемы, найденные при настоящем допуске
1. Предыдущий генератор бюджета штурма обращался напрямую к таблице стадий обычного акта. Explicit authored standalone operation допускает проверенный бюджет из собственной строки, с прежним difficulty multiplier/cap. Обычная ветка расчёта не менялась.
2. Первоначальный gold cap2800 превышал реальный лимит малого standalone expedition. При cap1400 подготовка прошла, но та же попытка показала, что ни одного оплаченного защитника не было (996 бюджета Light, даже крепость оплачивается дороже). C++ отказал корректно, guard не ослаблен. Реальная стоимость конструктора учтена в пробном бюджете 3800, cap2800. При повторе оба уровня допускают native assault; оплаченная сторона0 проверяется свойством по фактической сборке, не подменой состава.
3. В первоначальном scripted escort без правильного открытия ворот команды не выполнялись; нормальные команды открытия/вывода 1–2 отрядов по наблюдаемому положению обоза дали реальные нативные победы, а idle проиграл. Это scripted control, не ручная игра.
4. При русских длинных названиях на 1280×720 пересечение подтверждено; теперь на тесной карте номера + доступный список, широкая раскладка лишь при фактическом отсутствии перекрытий. Не уменьшаем hit target.

## QA
Godot 4.7.2: финальный импорт exit 0, tools/lint.sh: 1354 файлов clean, tools/run_tests.sh --jobs=4 --require-native --filter=strategic,story_operation,story_strategic,test_morning_tutorial,test_credits,story_enemy_budget: 195 passed, 0 failed. strategic_play.tscn: 3/3 базовых дорог дошли до цели, 6/6 реальных боёв held, итог день4, 6420 золота, 53/60/60 человек. Обычная strategy.json сохранена. Сводная матрица ниже.

GL/Android/ручное прохождение 60–90 мин не заявлены. Оригинальные рисунки и контактные листы не выдаются за кадры GL. Все числа тестовые или пробные; утверждение финального баланса у автора.
# P6 survey method (developer diagnostic)

Exact engine: Godot 4.7.2.stable official; native owner required by the production StoryOperationBattle bridge. The tool uses `StrategicCampaign.begin / march / advance / retinue_offer / configure_retinue / fight / queue_order / conclude / retreat` and checks `world.cpp_ticks == world.tick`, `not world.cpp_failed`, native owner problem empty, actual terminal result and signed mission/tick. It verifies all authored missions in each route in order, and the goal at the intended waypoint. No private simulator writes, injected funds or synthetic receipts. All saves in a fresh isolated profile, not ordinary game slots. In failure-only diagnostics it builds detached proposed state and native packet headers to locate refusal; these never open a second native owner.

- North: 2280 march minutes, actual missions road_bandits, river_watch, ridge_assault, quarry_stand, last_stand.
- South: 2700 march minutes, actual missions road_escort, bank_watch, quarry_stand, last_stand.
- Two difficulties: Light=-1, Medium=0. Seeds 0..19 each; authored seed + 1009×seed index; actual native seed also reported (battle start adds day salt). Paired same seeds in idle/scripted. This is not a random player sample or physical FPS benchmark.
- Both policies select the actual offered opening 5+3 retinue and maximum legally offered funding, no story reward changes. They choose the first current authored story option, accept legal route contact bypass, settle the real native outcome and choose signed retreat on defeat (exact quote logged), then continue. No claim of every narrative choice or manual play.
- Idle issues no tactical commands. Scripted issues observed-state public commands every 5/15s: rout posts a shooter at an intact rampart; stand holds existing posts and counters a nearby courtyard threat with one melee squad; convoy opens actual east gate/grate, sends two individual ground squads to the moving convoy and engages observed blocker; assault sends existing ram/guns to the visible gate and ladder to non-gate intact wall, makes a bounded sequence of five affordable temporary hire offers, buys at most one replacement ram, leaves 400 gold, sends assault force toward keep after a usable breach/access or 120s. These are simple reproducible test policies, not automated optimized bot balance or real user behavior.
- Rejected public commands counted, including reasons; accepted-but-native-rolled-back commands treated as errors (not silently dropped). Native defeat is gameplay, not execution failure, provided the signed retreat is applied and route continues. No arbitrary reset on defeat, no reliance on hidden enemy schedule.
- Bound: 160 route actions, 60000 ticks/battle, 20 seeds/bucket. CLI `--route=north|south --level=-1|0 --policy=idle|scripted --start=0 --count=20`. To rerun exact data:

```sh
p=$(mktemp -d)
mkdir -p "$p"/{data,config,cache}
HOME="$p" XDG_DATA_HOME="$p/data" XDG_CONFIG_HOME="$p/config" XDG_CACHE_HOME="$p/cache" \
  godot --headless --path . res://tools/strategic_survey.tscn -- --route=north --level=0 --policy=scripted --count=20
```

Run eight distinct buckets (2 routes × 2 levels × 2 policies), calculate 160 routes and expected 720 actual battle verdicts, not counting map projections as combat. Survey output starts with data+companion+runner+order policy+diagnostic hashes, includes every actual native mission seed/tick/receipt summary, opening and remaining resources, casualties, end gate/keep HP, retreat quotes, accepted/refused/dropped orders and goal marker.

No full chapter manual 60–90 min walkthrough, no human balance acceptance, no Android physical performance claim. Existing ordinary Act I data and C++ ABI untouched.

## Рисунки и экран

- [Расширенная карта](../art/strategy/map_reinhard_p6.md) ([контроль привязок](../art/strategy/map_reinhard_p6_registration.jpg)); 10 мест и 10 рёбер. Карта использует те же игровые координаты; впечатанные в пейзаж дороги не заменяют игровой граф.
- [Фишки операций](../art/strategy/ui_mission_tokens.md), [три дорожных иллюстрации](../art/strategy/ui_story_vignettes.md), [разбойники и обоз](../art/strategy/ui_mission_scene_pair.md), [штурм и последний рубеж](../art/strategy/ui_mission_scene_ridge_pair.md). Четыре 768×384 контекстные иллюстрации появляются только в подходящем широком слоте, не показывают исход боя. Источники .png.source, рецепты, импорты и CREDITS в репозитории. Все изображения имеют оригинальное происхождение; сторонние картинки не использованы.
- 15/15 тестов семьи карты с финальными импортированными текстурами, включая русский каталог. На узкой карте — номера мест при невозможности развести подписи, на широком экране — подписанные места при фактическом отсутствии наложений. Настоящего GL-кадра в этом Linux окружении получить не удалось, Xvfb не создаёт сокет; Android/Windows не запускались.
- Отдельная проверка 4 фактических текстур × 3 размера окна: 1920, 1280 и 740. В широком режиме каждый рисунок помещается в 146 px высоты, CTA отдельно; на 1280 и 740 рисунок скрывается, CTA остаётся доступной (42/42,22 px); снимок состояния байт-в-байт неизменен. Это layout+resource probe, не рендер GL.

## Первый замороженный кандидат P6 (01–02 января)

`data/strategy_expanded.json` SHA256 `7fa151822283e1e4ce31aaf223bf4eed946af190906471f95d2d852023d58b6e`.

Ровно 20 зёрен в каждой из 8 ячеек: 160/160 маршрутов дошли до цели, 720/720
реальных нативных итогов; 3451 команда принята, 40 безопасно отвергнуты владельцем,
0 потерянных принятых команд, 0 ошибок выполнения. Поражение само по себе не ошибка
исполнения: путь продолжается после подписанного отступления. Не было отката на GDScript.

| Дорога | Сложность | Тактика | Дошли | Казна: медиана | Люди: медиана (мин.) | Календарь, мин. |
|---|---|---|---:|---:|---:|---:|
| север | Лёгкая | без приказов | 20/20 | 4260 | 23 (11) | 7080 |
| север | Лёгкая | сценарий | 20/20 | 4400 | 18 (4) | 7080 |
| север | Средняя | без приказов | 20/20 | 4260 | 23 (9) | 7080 |
| север | Средняя | сценарий | 20/20 | 4260 | 10 (2) | 7080 |
| юг | Лёгкая | без приказов | 20/20 | 5160 | 23 (14) | 5820 |
| юг | Лёгкая | сценарий | 20/20 | 5660 | 22 (10) | 5820 |
| юг | Средняя | без приказов | 20/20 | 5160 | 23 (9) | 5820 |
| юг | Средняя | сценарий | 20/20 | 5660 | 25 (14) | 5820 |

Сопровождение обоза: без команд 0/20 побед на каждой сложности, с командами 20/20 на
каждой. Штурм: без приказов 0/20 на обеих, scripted 19/20 на Лёгкой и 0/20 на Средней.
Последний рубеж: на Средней scripted 0/20 на каждой дороге, отступление сохраняет
возможность продолжать. Разбойники часто побеждаются без приказов (19/20 на каждой).
Речная и береговая обороны слишком пассивны. Это проверка пространства исходов, а не
доказательство сбалансированности. Южный путь в этом кандидате лучше по календарю и
казне, поэтому сроки нужно развести; подготовлен отдельный следующий кандидат (без
подмены результата этой матрицы). Средняя сложность штурма ещё не принята. Нужна
ручная проверка управления, первых лёгких боёв и ощущения цены риска.

CI #431 (родительский P5): 11/11, run 53203575105; CI данного P6 дерева ожидается.

## Второй замороженный кандидат: длинный южный обход

Изменены только две южные связи `river_mill→south_bank` и
`south_bank→quarry_post`: 420→1320 минут каждая. Новый SHA256 данных
`8561bbcfa58a933d28c545bbfc6d6a361205af46e225846bb0738e67df435d38`.
Север теперь действительно быстрее по общему стратегическому календарю: 7080 минут
(день 5, 5 боёв) против 7620 (день 6, 4 боя). Дополнительный рассвет юга даёт только
существующие доходы, а не новую награду. Отдельный повтор всех восьми ячеек на новом
хэше: 160/160 походов, 720/720 настоящих нативных итогов, 3444 принятых, 40 безопасно
отвергнутых команд, 0 потерянных, 0 ошибок исполнения. Северный результат не
пересчитан из старых логов; заново пройдены обе дороги. Новый тест маршрутов и
родственные проверки 5/5.

| Дорога | Сложность | Тактика | Дошли | Казна, медиана | Люди, медиана (мин.) | Календарь, мин. |
|---|---|---|---:|---:|---:|---:|
| север | Лёгкая | без приказов | 20/20 | 4260 | 23 (11) | 7080 |
| север | Лёгкая | сценарий | 20/20 | 4400 | 18 (4) | 7080 |
| север | Средняя | без приказов | 20/20 | 4260 | 23 (9) | 7080 |
| север | Средняя | сценарий | 20/20 | 4260 | 10 (2) | 7080 |
| юг | Лёгкая | без приказов | 20/20 | 5300 | 23 (14) | 7620 |
| юг | Лёгкая | сценарий | 20/20 | 5800 | 22 (7) | 7620 |
| юг | Средняя | без приказов | 20/20 | 5300 | 23 (9) | 7620 |
| юг | Средняя | сценарий | 20/20 | 5800 | 25 (12) | 7620 |

### Почему Средняя не требует ослабления ядра или защитников вслепую

Отдельная диагностическая выборка (старый замороженный hash, та же северная
цепочка и неизменные боевые параметры): первоначальная политика пробивает ворота,
но расходует лишь 1260 из 2800 золота и бросает войска к замку без подавления башен.
В трассе seed 0 пятеро атакующих вошли во двор к t4400, все пехотинцы погибли к t5600,
две машины и 1540 золота остаются до t18000. Это не жёсткая блокировка прохода и
не основание принудительно завершать бой, игрок может восстанавливать боеспособность.

Другая законная тактика: осадные машины подавляют наблюдаемые опасные башни перед
наступлением, затем оплаченные временные войска идут к замку. Три отдельно
проверенных семени 0–2 дали 3/3 побед (t10679, t7535, t10752), во всех затрачено 2535
из 2800, замок 0 HP, 30/29/30 принятых приказов, 0 отказов и потерь команд,
постоянная дружина не потеряла людей в этом бою. Это доказательство реализуемости,
**не** 20-семенная приёмка человеческого баланса. Старые 0/20 и 0/10 честно остаются
в отчёте и характеризуют конкретную слабую политику управления.

В ходе отдельного UI воспроизведения на нативном штурме выяснилось, что реально
допущенных владельцем предложений 25, тогда как панель показывает 35, включая
недопущенного медика. Исправление панели отнесено к следующему пакету P7;
ограничение native owner не ослабляется.

Некоторые лёгкие обороны и разбойники по-прежнему часто выигрываются без приказов;
ручное авторское прохождение и физический Android не проверены.

Итог повторного кандидата: Godot 4.7.2 import exit 0, lint 1355 файлов clean,
`tools/run_tests.sh --jobs=4 --require-native --filter=strategic,story_operation,story_strategic,test_morning_tutorial,test_credits,story_enemy_budget` — 196 passed, 0 failed. Один конфликт
двух независимых фикстур (незаконченный тестовый пролог) воспроизведён красным в
точном шарде; синтетический setup теперь очищает только незавершённый тестовый
профиль до получения baseline, не удаляя уже подписанный слот, и прекращает тест
при отказе допуска. Тот же шард 38/38 зелёный; второй 39/39. Код сохранения не
трогался в P6. Полный CI этого повторного кандидата ещё предстоит.
