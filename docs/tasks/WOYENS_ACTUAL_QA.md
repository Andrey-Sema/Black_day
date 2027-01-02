# Woyens exact siege QA — ABI 101, 2 January 2027

Scope: the two newly authored strategic-only operations; the legacy prologue entries are unmodified. Author-confirmed second-siege timeline is quiet days 1–2, all five waves on day 3. All prices are from the current `units.csv` full-squad price and the director's engine-price catalogue, not hypothetical gold or a count of spawned sprites.

- Authored source `data/prologue.json` SHA-256: `8bf8fe92443c1181aebb22481d159daf0200f259765c53bc7ac38488ed00cd7f`.
- Final ABI101 Linux debug binary SHA-256: `23154c55e9964b170adcb881647afd803d784b88585fcefea7dde78caabba245`.
- Final native source patch SHA-256: `53e91d95aaaf6d184bf4d00cda69826c58ccbc17df81e6aa187275782bd9b112`.
- Godot 4.7.2 stable Linux, headless. One run for each distinct policy. No FPS, Windows or phone performance claims.

## Intended and actual costs

| Operation | Intended attacks | Ordinary squads | People | Machine counts |
| --- | ---: | ---: | ---: | --- |
| First, days 1/2/3 | 3000 + 4000 + 5000 = 12000 | 63 | 473 | 2 ballistas |
| Second, final day | 5000 + 7000 + 70000 + 60000 + 58000 = 200000 | 850 + 1 general | 5059 | 9 catapults, 9 ballistas |

First costs 11,400 troops + 600 ballistas; E 6600/N 2980/S 2420. Second costs 192,610 ordinary troops + 280 general (`drill_captain`, tier4, size1) + 7,110 engines; E 79,800/N 60,100/S 60,100. First tiers1–3; second tiers3–4. The general is ordered east at 300 seconds, paid inside wave 3, and actually spawned at that tick. Every late three-ballista group is +60 seconds from its heavy wave.

## Actual normal-stat controlled second-day-3 diagnostic (not progression)

Started a legal fresh Light garrison in a separate process, temporarily aliasing the authored second entry in memory; no prior victory, no carried-state claim, no grants. Existing paid StoryBot preparation, two actual quiet dawns, 187 fit at launch (192 own actors), keep2050. No battle orders; deliberately measures ordinary idle loss and native deployment. Exact source unchanged.

| Game seconds | Paid | Due backlog | Future not yet due |
| ---: | ---: | ---: | ---: |
| 30 | 5,000 | 0 | 195,000 |
| 135 | 12,000 | 0 | 188,000 |
| 300 | 13,260 | 67,840 | 118,900 |
| 360 | 82,000 | 0 | 118,000 |
| 453 | 141,100 | 0 | 58,900 |
| 480 | 142,000 | 0 | 58,000 |
| 481.75 (terminal) | 142,000 | 0 | 58,000 |

Actual **DEFEAT**, tick9635, winner1/outcome3. 77/77 due rows fully landed, 24 later rows never due. 604 ordinary squads+1 general / 3594 bodies, 6 catapults and 6 ballistas; peak sampled enemy alive3273. Ordinary director spent0, dropped/fallback0. Independent Python audit compares every row with source CSV/prices and actual native terminal receipt. Fresh native replay exact; settlement once; duplicate refused byte-identically. Proof `defense-v22:27749ed49b6312b9fcde163b0a55cadcffcd041cb0d41df1c3a3886fbcf3422c`. Headless mixed simulation/transport tick p50=.227ms/p95=2.819ms, total11.48s over9635 native ticks; replay13.576s. No player victory or final-wave deployment claim.

## TEST-ONLY endurance capacity (K's one actual stress run, independently audited)

Same exact authored enemy rows. Fixed synthetic keep90000, wall/gate20000, ring corner/gatehouse10000, hold600s and allied captain max HP50000 in memory only, no change to production data or enemy rules. This case is not real player balance, or a secret ending from a lawful run.

At 567s: 199,100 paid, all5059 actors, 9 cats+6 ballistas, 900 future. At 600s: **200,000 paid / 101 of 101 rows**, all5059 bodies, 9 cats+9 ballistas, zero due/future shortfall. Actual artificial HELD terminal tick14400 (720s), winner0/outcome1; peak sample4340 hostile and4527 total alive. Ordinary spent0, no drops/fallback. Fresh replay exact; duplicate settlement refused unchanged. Independent row and price reconciliation passed. Proof `defense-v22:289d35e0c96a350dd328d424a6593cc56b956109fef9344214db280dadeb716c`. Tick p50=1.840ms/p95=6.297ms, mean2.562ms, total41.95s; replay49.142s. Mixed headless simulation/transport timing with concurrent builds, not FPS.

## Real signed FIRST → SECOND → evacuation → road

Separate actual gameplay fixture from the first siege's three native paid wins. The first operation's completed state was signed and the second carried its actual same-fort damage and resources. Initial copied profile SHA `4f6e52962af338662b08555b75cd997444e025322b4d9494e786093c60501ff5`; original verified unchanged after the run. No raw profile/signed save is attached to this report.

Cold reopen SECOND D1 matched exactly: 7086 gold,0 powder,184 fit,35 squads,keep2650. Existing lawful balanced preparation spent money in each day; actual quiet dawns gold468→763 and gold187→455, not a free purse reset. D3 paid preparation had174 gold/990 powder/316 fit/60 squads. Actual signed cargo choice debited87 gold/30 powder, leaving87/960. D3 continued with normal stats, six gates including inherited damaged gate340/1309, 329 own actors at tick0. Actual existing combat bot issued legal commands; evacuation orders only after the engine opened the western objective at t6000.

| Tick | Actual event |
| ---: | --- |
| 6000 | Paid13260; actual evacuation open, 309 people; threshold155 |
| 7200 | Paid82000, 51 escaped |
| 8400 | Paid83470, 177 escaped (threshold met) |
| 9495 | Native AWAY, keep destroyed, 261/309 escaped, required155 |

Terminal actual **evacuation** (winner0/outcome2; phaseVICTORY), not held castle. 141,100 paid, all74/74 due rows; 58,900 future (final W4 ballistas plus W5), 3594 enemy bodies, 6 catapults+3 ballistas. Fresh native replay exactly reproduced all639 accepted orders, custom604 accepted/0 refused, no drop/fallback; 9495 native ticks. Receipt settled once; duplicate refused unchanged. Signed final profile cold reopen SHA `708e4975095beb0c4e5daaf750b48cf9bbc9de674cb42a5e64a78da3ed724156`. Actual manifest includes261 people,48 civilians; 48 of the309 did not escape (not a claim about their individual fate). Two distinct resident carriers each had8 survivors, actual delivered87 gold/30 powder, and the real strategic road opened with exactly87/30. No extra battle treasury money transferred; actual receipts only. Proof `defense-v22:548eed6b2ac85f0c9c2dba61cb960841392c69153c60391976212a4b12ee636e`.

## Reproduction / limitations

The QA scripts are off-tree developer diagnostics executed with isolated HOME/XDG directories. The first controlled diagnostic uses the final authored data SHA, calls the existing paid StoryBot preparation and SceneCalendar quiet/day functions, runs native defense, and compares the actual receipt `script_plan_v1` against the exact price schedule. The durable diagnostic explicitly changes only defensive in-memory capacity, not native source or data files. The actual signed continuation uses the existing real first-siege QA harness, copies the entire new QA profile+save journal into separate directories, cold opens the two-siege route through StoryFlow, pays preparation and cargo through existing APIs, receives the native result, closes/reopens the signed profile, and begins the strategic road from its returned manifest.

For independent reconciliation run `python3 audit_native.py <repository> <authored-prologue-json> <terminal-log>`; it rejects any future-row deployment, count overflow, wrong gold, drop/fallback, replay or duplicate-stamp failure. This is test evidence only; no raw profiles or scenario grants should be committed. Real player hand-play, Windows/Android GL, physical performance and player balance remain separate acceptance work.

## Additional independent story verification

## Проверки исходников и границ (Linux, Godot 4.7.2 ABI101)

- `tools/run_tests.sh --filter=sim/test_woyens_story_route,sim/test_realized_expedition_spec,sim/test_strategic_prologue_days,sim/test_strategic_prologue_recovery,sim/test_strategic_battle_ui,sim/test_native_evacuation_settlement,unit/test_locality --jobs=2`: **35 passed, 0 failed**. Это снимок перед дополнительным строгим запретом прямого расчёта без нативной квитанции; ниже его отдельные проверки.
- Расширенная локальная проверка замороженного исходника до отдельного барьера AWAY: `tools/run_tests.sh --filter=sim/test_woyens_story_route,sim/test_require_native,sim/test_reserve_engine,sim/test_prologue,sim/test_story,sim/test_realized_expedition_spec,sim/test_strategic_prologue_days,sim/test_native_evacuation_settlement,unit/test_locality --jobs=2`: **190 passed, 0 failed** (100 + 90); в том числе обычный бот достиг конца первого акта, прошли все двенадцать обычных сцен и старые маршруты, бюджеты, операции, сохранения.
- На замороженном пакете после этого запрета `tools/run_tests.sh --filter=sim/test_woyens_story_route,sim/test_realized_expedition_spec,sim/test_story_battle_role --jobs=1`: **15 passed, 0 failed in 11.74s**.
- `tools/run_tests.sh --filter=sim/test_require_native,sim/test_reserve_engine --jobs=1 --no-native`: **13 passed, 0 failed in 7.09s**. Обе новые активные осады явно отказаны с `native code switched off (--no-native)`, без тиков, изменения подписанного утра и перехода; старый резервный бой работает как прежде.
- Дополнительная независимая проверка условия AWAY: на той же фактической нативной квитанции искусственно заменён счётчик ушедших на величину ниже порога и отдельно изменён процент порога. До дополнительного барьера: **5 passed, 1 failed**, два сработавших отрицательных утверждения. После добавления проверки фактически заданного порога, при `tools/run_tests.sh --filter=sim/test_woyens_story_route,sim/test_native_evacuation_settlement,sim/test_strategic_prologue_days --jobs=2`: **13 passed, 0 failed**, включая тот же правильный AWAY и прежние восьмидневные операции.
- `tools/lint.sh`: **1406 files clean** после финального двухфайлового барьера.
- `godot --headless --path . res://tools/strategic_play.tscn`: все три уровня (`-1,0,1`) `goal=true day=4`; соответственно 53/60/60 бойцов. Это имеющийся короткий игровой сценарий, не ручная новая осада.

Числа относятся к разным фильтрам и частично пересекаются; **не складывать** их как независимые тесты. Полная CI-проверка после объединения пакетов и Windows-сборка — отдельные результаты команды.
