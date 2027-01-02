# ABI99: настоящий медик, нанятый во время ночного рейда

Кандидат обычной игры от точного ABI98 (#436, локальный эквивалент `d1637ff51915e80f28178073a88c8976afdad1bc`, 0.42.8). Эта правка не меняет сюжет, баланс, расписание рейдов, геометрию, сохранения, активный Rally/SEAL или наступательный наём. Версию игры и окончательную сборку сводит P0. Цель — один реально работающий независимый компонент конструктора, а не снятие ограничений на все типы бойцов.

## Что видел игрок

Независимая проверка живой кнопки ReinforcePanel на подписанной, действительно существующей Salt Road day2 NIGHT (после законных infirmary, steel vest, deployment, 2225→1895G) обнаружила 35 кнопок, 19 включённых, но лишь 13 доступных у нативного владельца. Шесть из них ошибочно активны: medic165, drummer200, witch_hunter235, winged_hussar310, curse_mage325, fire_mage440. Нажатие фактической кнопки medic давало «the C++ battle has no such order for this selection», без списания денег/отряда/тика. Тот же боевой экземпляр принял обычного сапёра за205, 80/80 C++ тиков и точный повтор. Это **отказ приказа внутри здорового владельца**, не падение C++ и не ошибка pathfinding.

Формальная красная регрессия ABI98 на том же подписанном исходнике с этими настоящими подготовками: ожидаем новый отдельный quote index13 после 13 прежних, получаем -1; локальная команда найма действительна, C++ отказал. `test_native_raid_medic.gd` — 0 passed/1 failed, exit1. После отдельного контракта ABI99 этот тест зелёный, оплаченный medic реально появляется, занимает одно место, цена165, не оплачивается вторично, работает нативный тик и точный повтор.

## Контракт и границы

- Глобальный `ADMITTED` не расширен. В старом `Raid.configure` остаются исходные sorted quotes, 21-скалярная запись, прежние ID и семантика. Новая необязательная `raid_specialists` callable v1 отдельно дописывает ровно одну типизированную роль MEDIC **после** всех прежних типов Raid / Castle / Written, до таблицы matchups. Новый `quote` в конце, прежние quote и type indexes не сдвигаются. Нет ветвления по названию замка или seed.
- Native validates authoritative generation, t0, actual active raid, already initialized ordinary purse/muster/room, new row count/length/version/finite values, one-time call and explicit team0 infantry healer role, ranges, prices, voice, capacity. Invalid extension staged in a temporary core and cannot poison the already admitted ordinary roster; old packet path continues. `Care.raid_matchups` expands in actual type-ID order without shifting original dynamic types and without bypassing original base checks. Original rank2 and written slots remain in place.
- `RaidOffer.role` defaults to ORDINARY. For the new row `MEDIC`, definition gains `SPECIALIST|VITAL` exactly as an imported starting medic does; after actual successful enlist `s.spirit.role=MEDIC` before treatment. The already implemented native medicine resolves actual patients, same-level/reach, most wounded, one treatment per group, not a separate copied GD healer. No per-tick new loop for old battles. One extra definition and expanded matchup square at t0 (2N+1 values when N old types); one-time staged setup copy, not asserted FPS/VRAM improvement.
- Source price/dynamic tags derive from normal signed campaign preparation. The existing native room, gold, kit, muster, actual hire/receipt and replay rules are reused. Invalid player price is refused; one charge per hire. A failed landing has no charge by the existing mechanism; this package does not create a new ability to build in the field or bypass blocked space.
- Only **night raid MEDIC** is newly supported. Offensive `hire(medic)` remains unsupported, as do offensive Rally/SEAL. Drummer, standard, witch hunter, mages and winged hussar need their own role/identity contracts; royal relief identity exclusion explicitly preserved. Do not infer all roles now work. Existing current authored story has no active written-calendar missions; the old written contract is still tested by its existing legal synthetic fixture, not claimed new playable content.

## Реальный положительный эффект

Исходная подписанная `tests/sim/fixtures/salt_road_d2_night.json` без infirmary (никакого второго эффекта лечения), без прежнего медика. Тестовые числа собственные: 165 цена, heal=7, range=105, interval=8. `RaidHireCommand(1,medic,165)` действительно даёт четыре тела в отряде id4 и один платёж. Gate9 уже HP0, поэтому не выдаётся лишний приказ открыть разрушенные ворота. Герой получает допустимый attack-move внутрь стены; medic законно следует за реальным раненым. Никаких прямых присваиваний HP, позиции, роли или победителя. На t2743 настоящий enemy HIT по пациенту11, на t2748 по расписанию медика HP111→118/153. 140 фактических принятых приказов, 2748/2748 C++ тиков, 0 dropped; новый владелец повторяет proof **точно**. Независимая GD симуляция той же входной подготовки, тех же 140 приказов и проверяемых параметров лечения получает тот же эффект, тот же полный нормализованный proof `defense-v22:dfc421d95ebc181b958e5bbdf728661dc5b50f79bc30ad6e0cf374244b088e47` (все проверяемые поля по текущей схеме). Значение HP/время попадания — наблюдение, тест не фиксирует баланс бойцов произвольными табличными числами.

Дополнительная законная подготовка по существующему тесту выигранного ночного рейда (seal, изучение/наём капитана) покупает того же medic. Реальная подписанная `BattleSave.write/read` на t400, новый владелец с точным proof и тем же расходом; законченная победа t5059 исключительно на C++, полный повтор от t0, `CampaignCodec` подтверждён, один платёж `[-165]`, повторная попытка расчёта отвергнута без изменения состояния. Короткая проверка 42 состояний ниже не считается этой полной победой.

Положительный сценарий «новый medic с armory kit» отдельно **не подтверждён**: в настоящем подписанном Salt d2 рынок и кузница выведены из строя до дня3, поэтому попытка законно выковать kit на этом исходнике не дала kit. Не правили сохранение для появления скидки; старые тесты общей raid kit-экономики проходят. На этом же действительном исходнике отдельная зелёная проверка после законного приобретения rank2: два настоящих medic, 165+165, два слота, третий отказан, ноль kits_used, 80/80 C++ тиков и точный повтор.

Отрицательные нативные проверки на том же актуальном t0 bootstrap: роль 0/2/3/4/1.5/INF; version 0/2/1.5/INF; неправильная цена 0/−1/165.5/INF; чужая сторона, кавалерийский template, удвоенный definition/обрезанная строка, неверное поколение, повторный вызов. Снимок прежнего установленного владельца не изменяется; после ошибочных пакетов правильный typed MEDIC ещё можно присоединить, развернуть таблицу и принять настоящий quote в открытом владельце. Обычный старый `raid_hires` поддерживается независимо.

## Совместимость и независимые проверки

Инструменты `tools/qa/raid_old_packet_capture.gd` и `tools/qa/raid_medic_old_compat.gd` читают реальные подписанные текущие входы через обычную подготовку, не заменяют игровой бой. Первый захватывает **неизменённые байты старого** пакета из настоящих bootstrap templates, без изменения state. ABI98 и ABI99, Salt d2 обычный и реально купленный rank2, SHA256 точно совпадают:

| Старый пакет | Размер definitions / quote (float64) | SHA256 definitions | SHA256 quote |
|---|---|---|---|
| rank0 (13 quotes) | 416 / 289 | `716383cdc048b2a90ccbd7c97a3fe1a9421ce2f76506a832c91ea069d06f415d` | `3da9c994286302fb1e011c8c4c83ea450f4b3cc498fa03d52d135c688c9626aa` |
| rank2 (16 quotes) | 512 / 352 | `f90d5c9545f415964841a8cd0f501875ce94d31bbd11b99266eab2a536f8b20c` | `552a8c2dea334cc508cd54774633302141ae47aa4aa34974a4ade8f8934c6c43` |

Второй инструмент: rank0/rank2 × без приказа и с настоящим старым наймом сапёра, 4/4 точные прежние quote IDs, **все прежние type IDs**, t0 и t720 proof на ABI98 и ABI99, нулевые потери приказов, 4/4 точные повторы. Append medic quote13/16. 12 попыток с другими устаревшими исходниками отмечены `unverified_fixture`; они исключены, не посчитаны за успех. Exit0 инструмента сам по себе не означает, что каждая предлагаемая fixture проверена.

Третий независимый инструмент `tools/qa/raid_old_owner_checkpoint.gd` проверяет именно совместимость владельца между ABI: процесс ABI98 записал из реальной подписанной rank2 Salt d2 кампании и принятого приказа sapper205 диагностический checkpoint полного replay на t400, SHA файла `431c00b6096d80d6c66a13a345411dcda9449dcb5b0910f55a15b81842af3d78`. Отдельный ABI99 процесс прочёл тот же файл, повторил ровно400 тиков, получил прежний proof `defense-v22:e1025b549eb24e6545ff151cf957d94648ab687feab2af2dd41394267f7d5a11`, тот же расход205, прежние type/quote slots и новый medic16 после них, exit0 обоих. Диагностический файл содержит настоящий подписанный CampaignCodec + Replay + proof, не production BattleSave. Игра по-прежнему намеренно ограничивает BattleSave версией сборки; отдельно проверена обычная подписанная ABI99 BattleSave.write/read в текущей сборке. Политику чтения межверсионных сохранений не изменяли.

Независимый player-like матричный прогон по тем же 42 настоящим legal состояниям (agent QA, точное frozen ABI99 production + Linux debug): 42/42 допущено, 30 240/30 240 native ticks, 346 принятых приказов, 0 отказов/откатов/остановок/запасного пути, 42/42 точный новый owner replay. Все 42 input hashes совпали с ABI98; 41/41 не затронутых кейса с прежними proof и логическими результатами целиком идентичны (кроме времени выполнения). Единственная обнаруженная старая ошибка Salt Road night medic теперь принята, реально id4 платно нанят, настоящий приказ к герою [324,-334] принят в t381. Это ограниченные checkpoint до t720, не 42 завершённых осады/квитанции и не новая карта или общий pathfinding fix. Предыдущий baseline: 41 чистый checkpoint +1 известное generic отказание приказа, 344 принятых, одна отклонённая команда, 0 владельцев потеряно.

Отдельная UI ветка другого агента с этим точным native набором: 28/28 её focused tests, 14/14 принятых и enabled quote против ABI98 13/13; medic автоматически доступен за165, другие пять несовместимых видимых строк отключены с причиной, без скрытого исчезновения или переключения на запасное ядро; реальные нажатия: один допустимый сигнал, один платный medic/4 тела, 80/80 native ticks, 0 drops, exact replay, no pre-settlement ledger debit. UI читает фактического владельца, а не список по имени миссии. Эта UI правка будет сведена P0 и ещё не часть этого core diff; полный совместный CI обязателен.

## Команды проверки

```sh
godot --headless --path . --import
tools/lint.sh --jobs=2
tools/run_tests.sh --jobs=2 --filter=test_native_raid_medic,test_raid_hire,test_session_defense_raid,test_session_defense_story_raid,test_native_raid_receipt_lifecycle,test_session_castle,test_written_encounter_binding,test_session_defense_castle,test_session_defense_medic_click,test_session_morale,test_general_raid_duty,test_native_hero_vest,test_orders_taken_back,test_reserve_engine,test_require_native,test_native_expedition_vest
godot --headless --path . -s res://tools/qa/raid_old_packet_capture.gd
godot --headless --path . -s res://tools/qa/raid_medic_old_compat.gd
# Для меж-ABI диагностического повтора один пустой XDG_DATA_HOME, два процесса.
# На ABI98 используйте копию скрипта (из этой ветки), --path его рабочей копии.
godot --headless --path . -s res://tools/qa/raid_old_owner_checkpoint.gd -- --write
# На ABI99 тот же временный XDG_DATA_HOME, но код/библиотеки кандидата:
godot --headless --path . -s res://tools/qa/raid_old_owner_checkpoint.gd -- --read
godot --headless --path . -s res://tools/act1_cpp.gd -- --jobs=1
```

Локально собраны все 6 библиотек из одного неизменённого native tree (SCons 4.11.1, godot-cpp `c83a65144f01ad65b4fbbca76f1a4108d2fca1f2`, Linux/Windows x86_64 debug/release, LLVM-MinGW UCRT 20251007 / Android ARM64 NDK r28b debug/release). Во всех `-ffp-contract=off`, `-fno-fast-math`, Werror, запрещённых FP флагов нет. `tools/check_native_glibc.sh`: max GLIBC_2.38 обоих; `tools/check_android_native.sh`: AArch64, entry, 16KiB ELF segments обоих; Windows `file`/`llvm-readobj`: PE32+ x64, экспорт `black_day_library_init`, не импортируют libc++/libunwind/libstdc++. Реальный запуск Windows/Android и полный CI на сведённой ветке — отдельные ворота приёмки.

| Библиотека (bin/) | SHA-256 |
|---|---|
| libblackday.android.template_debug.arm64.so | `9f7246ccc806b8316db55ebc14b24e55bb959f304c8f4a6b0b1fb7e6df019a88` |
| libblackday.android.template_release.arm64.so | `b8e57b8fafe67726eddba595cf47fdbdda5e113a928dd0783940a420e3471783` |
| libblackday.linux.template_debug.x86_64.so | `6014739a5dd856fc35f33077e652a6da921da3e5f5bbda891a994194de2584c3` |
| libblackday.linux.template_release.x86_64.so | `806c682b17d5952bde4c1babe4c41c5cdcc1906b96bbe3241e46c4556d2a11e1` |
| libblackday.windows.template_debug.x86_64.dll | `522eb44acf1d5d20ff5fc972ccadb26a3545bbcaa731d036429cf1d6ecbdb253` |
| libblackday.windows.template_release.x86_64.dll | `07a0b1262fc1c9e9a89572fca551a288ee0fad009c596ae58202f9bda9c6d78c` |

Локальный результат: `test_native_raid_medic` 5 passed / 0 failed (20.30 s, exit0); объединённый повтор перечисленного focused набора 66 passed / 0 failed (2 процесса, exit0, в том числе 5 новых). До этого исправили только ошибку тестовой подготовки с неработающими рынком/кузницей: первый расширенный прогон 65 passed / 1 failed не выдаём за зелёный, затем реальный rank2/2 слота и весь focused прогон повторены. Финальный `tools/lint.sh --jobs=2`: 1302 файла, exit0. `--import`: exit0, в облачном редакторе лишь непроизводственный ObjectDB snapshot-directory diagnostic; тесты и диагностические скрипты выполнялись, ошибок парсинга/выполнения в финальных зелёных прогонах нет. На момент фиксации отдельный канонический `act1_cpp --jobs=1` ещё выполняется (первые 9/12 сцен C++); полный итог в PR отдельно, не замена CI.

## Сведённый кандидат 0.42.10, ABI99

Поверх замороженного нативного пакета добавлены проверка согласованности видимых предложений найма с текущим владельцем и независимые QA-сценарии. `tools/run_tests.sh --jobs=2 --require-native --filter=test_native_raid,test_raid_,test_native_hero_vest,test_native_hero_seal,test_native_hero_inspiring,test_native_expedition_vest,test_realized_expedition_spec,test_session_roster,test_session_expedition,test_reserve_engine,test_orders_taken_back,test_story_reinforce_filter` — 68/68, exit0; импорт exit0, lint1306, GLIBC ≤2.38 и AArch64/16 КиБ проверены. Файлы нативного владельца и библиотеки не менялись после доказательства лечения. UI на ABI99: 14/14 открытых кнопок совпадают с допуском, лекарь165 действительно нанимается через реальный UI, остальные пять неподдержанных типов явно отключены; обычные предложения GDScript при переключении остаются. [Независимый стресс-прогон](ABI98_PLAYER_QA.md): 42/42 контрольных точек и повторов, 30 240 native ticks, 346 принятых /0 необъяснённых отказов, 41/41 контрольная запись прежней ABI точна, лишь сценарий оплаченного лекаря закономерно изменился. Отдельно реальная подписанная ночная вылазка выиграна t5059, списание 165 один раз и продолжение с t400. Полный CI и Windows/телефонная приёмка ещё ожидаются.
