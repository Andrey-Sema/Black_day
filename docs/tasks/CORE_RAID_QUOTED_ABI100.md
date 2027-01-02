# ABI100: raid quote integrity and ordered resource reservations

Base: exact reviewed draft #439, 25b7ef0f513ca85bc4c60da78141ad7da6284632
(ABI99). No Rally/SEAL or other research changes, ordinary balance,
campaign/replay/signed-save schema or legacy save acceptance changes.

## Actual red case (not a hypothetical price mismatch)

Independent player QA prepared the existing signed
`raven_keep_d2_earned_storeless.json` using ordinary paid StoryBot and
warehouse actions, then won/settled/replayed a real 18000-native-tick
day battle. A genuine kit survived; the lost school was rebuilt with
a normal 200-gold payment at night. The exact prepared signed input
is `tests/sim/fixtures/raven_keep_d2_night_one_kit.json`, SHA-256
`b5a9e99720917c2feb505636418c545347bfa5f3311958e2ea49c3b14199c45e`.
It has 6727 gold, one kit, room two. No injected gold/kit/HP/position.
In ABI99, actual buttons quote sapper164 and medic132; both paused
clicks were accepted. C++ hired both, charged164 + 165 = 329 (33 more
than requested), whereas GD applied only the first stale-price-safe
hire. An independent process resumed the bad t1 signed checkpoint,
won the real raid in4998 native ticks, exact replayed it, settled
actual ledger charges [-164,-165], and consumed one kit. This was
a price-integrity problem despite correct deterministic replay;
not a native engine fallback.

The same independent audit on actual rank2 Salt Road night (no kit)
queued medic165, hero movement, sapper205, third medic165, all in one
pause. Only two landed/370 spent, so capacity and money were correct
but the third acknowledged hire silently disappeared.

## Corrective contract

* Keep existing quote definitions/type order/dynamic role and old
  `RAID_HIRE` two-word native diagnostic opcode. Old standalone raw
  behavior remains; an unpriced mixed list is refused. All actual
  public `RaidHireCommand`s now send the distinct four-word
  `[QUOTED_RAID_HIRE,index,expected_price,0]`. The public Replay already
  stores price; the quote is evidence of what the player requested,
  never authority to choose the price.
* Native pure scalar ordered reservations consume remaining room,
  gold, kits and actor capacity in journal order. `ORDER_LIST`
  validates the full pending sequence before mutating anything. A
  third hire, stale discount or aggregate purse/actor overflow is
  rejected before queue acknowledgement; prior pending orders stay
  intact. Ordinary non-raid lists skip the new reservation pass.
  The queue and panel call the same native preview with the already
  accepted pending hire intents; no duplicated GD pricing solver.
  A stale discount cannot silently turn into full price: wait for
  the tick, refresh the price, explicitly confirm a new command.
* Actual application rechecks the bound price; if an earlier order
  changes availability, a now-impossible quoted leaf is refused
  without debit or stopping the battle. Physical muster failure
  still creates no squad and costs nothing, and publishes an
  explicit native refusal notice (normal game outcome, not core
  error). The tick rollback path remains for real invariant errors.
* C++ stores observed successful squad IDs, exact quote and type
  indices, paid prices and kits used. The versioned `raid_hires_v1`
  view/receipt rows are checked against the actual reconstructed
  hire roster plus original authored quote and kit sequence. No
  campaign debit until the valid terminal receipt, exactly once.
  This is an additive internal publication/receipt check under
  owner100, not a new signed save or replay format; normalized
  snapshot schema and old valid one-order proof remain unchanged.
* A historical incorrectly-priced public journal cannot replay on
  the new owner by silently replacing its price. Replay refuses
  with a named saved-quote failure; normal build-gated save loading
  is unchanged. Do not claim cross-build compatibility for the
  prior buggy outcome.

## Focused verification (Linux Godot4.7.2 / native debug)

`tools/run_tests.sh --jobs=1 --filter=sim/test_native_raid_quoted`:
6/6 exit0 (2.76s). Tests pin their own prices (sapper205, medic165,
kit20%) and use the exact signed input above, not current economy
settings.

* Both actual last-kit directions: sapper164 -> medic132 refused as
  stale, refresh165 and accept; medic132 -> sapper164 refused, refresh
  205 and accept. No speculative spend, accepted journal only, exact
  native replay. Final corrected proofs
  `defense-v22:e73cdfc56f0e16cb75c823163ace94bebd8cefafc485abf862c2c201e582061e`
  and `defense-v22:9b5c40cf871108cdc64ad4561d8f814e3e384772c6e8516ee312db35db37b2d8`.
* Rank2 Salt Road actual no-kit mixed pause: 3 accepted (two hires,
  existing hero move), extra third explicitly denied, 370 gold,
  exactly400 native ticks and fresh replay.
* Raw wrong index/price/shape/reserved field/generation/tick,
  mixed unpriced and old standalone compatibility. With fixed
  expensive test-only offer prices individually affordable but
  cumulatively too costly, second denied; no speculative purchase.
* Refuse the old conflicting public journal without consuming tick
  or gold. Corrupt actual payment header/ID/quote/type/price/kit
  rejected by the projection/receipt cross-check.
* Signed in-build t1 save and reopen, real Raven night VICTORY
  t4787, all ticks native, exact terminal witness, ledger only
  [-164], kit1->0, state verified/audit empty, duplicate settlement
  refused without any mutation. The unconfirmed medic132 is absent.

## Independent checks / backward behavior

* A second agent reran the actual same-pause A/B reproductions on
  frozen owner100: rank2 third rejected, actual [165,205]/370 and
  t400/t480 proof identical to the previous valid behavior. Last-kit
  sapper164 + stale medic132 queued in one pause: stale refused,
  GD and C++ pay only164 at t1. Explicitly refreshed medic165 on t2
  yields [164,165]/329. Previous valid sequential proof identical.
* A **separate process** reads the new signed t2 checkpoint, won
  actual night at4787/4787 native ticks, fresh replay exact, settled
  only the approved pair [-164,-165], kit1->0, and rejected
  duplicate settlement byte-identically. This is not a test-only
  completed flag.
* Same 42 independently prepared player scenarios as on ABI99:
  42/42 clean, 30,240/30,240 native ticks, 346 accepted/0 refused,
  0 dropped/stops/fallback, 42 fresh exact replays. **All 42 full
  logical records and proof hashes matched ABI99** (only runtime
  timings excluded). These are bounded checkpoints, not 42 terminal
  victories.
* Native-required related suite 50/50, including the six quoted
  regressions above, previous defender/expedition armor, real
  medic treatment and terminal receipts, Raven day/raid
  tick-by-tick, role/quote UI, script map, and slow publication.
  Elapsed 216.90s; zero failures or engine errors. Separate
  `test_native_raid_quote_muster.gd` 1/1 checks the expected
  no-ground outcome using a raw adverse *test-only* courtyard
  constrained inside its actual keep exclusion after normal signed
  physical map bootstrap. Native accepted at t0, stepped t1,
  explicit notice/reason NO_GROUND, no friendly squad added,
  payment ledger [version1, spent0, kits0, count0], same price
  remains admissible next tick. Legitimate enemy wave still
  occurred. Not a claim that any authored player courtyard is
  impossible to muster.

All repeated test runs count as overlapping evidence, not new
unique cases. All six native libraries were compiled successfully from frozen native
source tree 306f56c02b346754e35b1c3d9ed41489a409af10. Linux G++,
Windows LLVM-MinGW x86_64, Android NDK r28b arm64 (API24); debug and
release each, no unsafe floating-point flags. Android ELF LOAD
segments align to 16KiB. Canonical Act I is a separate running gate.
Integrated UI/metadata CI is the root's final gate.
No Windows/Android runtime/FPS claim from cross-compiled libraries.

## Сведённая проверка UI и выпуска

Кандидат 0.42.12, Android code88, owner ABI100. Отдельная изначально красная проверка UI: 2 старых проходили, 3 новых (комплект, места, бюджет) воспроизводили ошибки; после правки 5/5 и 35/35 смежных тестов. Нативный владелец даёт причину отказа, не общий текст отряда. В действительном Raven Keep с одним комплектом на цене 80: до тика фактические 6727 золота/2 места, после принятия резерв80 и UI6647/1 (журнал ещё не списан), устаревшая кнопка80 отключена. После тика фактические6647/1, резерв исчезает; новая цена100 показывается и требует отдельного подтверждения. Повторно резерв не вычитается. Реальный Salt Road: 14/14 UI/native допусков, 5 неподдержанных отключены, лекарь165 принят, 4 бойца, 80 нативных тиков/точный replay без потерь. 10 000 неизменных обновлений не перестроили ни одной строки, среднее 4,24 мкс; 200 принудительных перестроений среднее 1,54 мс; не FPS.

Сведённый локальный `godot --headless --path . --import` exit0; `tools/lint.sh` 1308 файлов; `tools/run_tests.sh --jobs=2 --require-native --filter=native_raid,native_expedition,native_hero,siege_live,siege_projection,test_reserve_engine,test_held_frames,test_reinforce_panel,story_operation_assault` — 47/47, 0 failed. Два намеренно провоцируемых теста резервного движка ожидаемо выводят предупреждения. Это отдельный набор, не сложение с 51 целевым тестом и 42 независимыми нативными контрольными точками. Полный CI ожидается. Независимые подробности: [INDEPENDENT_ABI100_QA.md](INDEPENDENT_ABI100_QA.md).
