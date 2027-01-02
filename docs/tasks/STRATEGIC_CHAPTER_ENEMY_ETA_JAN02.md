# Enemy arrival estimate is distinct from the player's completed march (2027-01-02)

The raw #440 Windows GL frame `arrival-report.png`, 390×740 (source
70337619/tree 850dce4), showed an apparent contradiction behind the modal:
«Примерное прибытие: Владения Рейнхарда через 1 ч 00 мин» and
«Цель главы достигнута.» The string came exclusively from
`StrategicMapRoad._sighting`, not our column's travel readout. The completed
authored QA run is at minute 7080, with its own route inactive. It has a
confirmed public sighting of the Union patrol at West Road (minute 6600);
the valid estimate of that **enemy's** arrival is still 60 minutes. The
ordinary goal stop intentionally leaves a later real enemy contact possible
if the player explicitly advances the calendar.

Do not hide valid intel at goal or change its expiry/routing. Name the
existing authored army (fallback to existing localized "Enemy") on the
estimate itself, preserving the last report's location, age and uncertainty:

> Примерное прибытие врага: Разъезд Унии · Владения Рейнхарда через 1 ч 00 мин

The player's own route still displays "Цель главы достигнута." No balance,
story, rule, save format, ABI, or data changes.

## Evidence

- The precise fixed fixture reproduces a player arrival at t10 and a
  witnessed enemy ETA4. Before the fix, the test failed at t1 (enemy ETA13),
  t10 (enemy ETA4) and re-open from durable save (same ETA4). The old ten
  road UI tests passed; the new test alone failed.
- The new test selects a route, marches, bypasses witnessed contact, checks
  both our normal travel estimate and the named enemy estimate; checks
  at-goal status and unchanged signed bytes across reopen. At t12 the
  intel honestly expires; at t14 the actual later enemy contact still
  occurs. It uses fixed fixture minutes, not production balance.
- Independent actual signed-slot proof reproduces the #440 Windows capture
  input (real_chapter_11/road, native completed authored chapter), in a
  separate copied Godot user profile under Linux headless. Read-only
  snapshot: t7080, at_goal=true, moving=false, observed enemy age480,
  ETA60, stale=false. The source SHA
  7655d09b5d86c0969ab6d121806b2ba5a226a6b9c6bd005e2742570bbb8f985f
  remains identical after four layout changes/opening report/returning to
  map/scrolling the intel into view. Localized enemy sentence occurs
  exactly once. At 1920×1080, 1280×720, 740×380 and 390×740, projected
  intel label fits fully in scroll viewport after ensuring visibility;
  arrival-report return-to-map and sticky/desktop arrival targets stay
  inside window and ≥44 physical px. For 740×380 the intel requires scrolling,
  as before. Heights of localized label: 105/86/39.76/79.02 px. This is
  headless geometry, not post-change rendered Windows or phone evidence.
- Exact old real screenshot and new headless proof are separate;
  integrated candidate Windows render should verify the wording.

## Verification

`tools/run_tests.sh --jobs=1 --require-native --filter=test_strategic_map_road_ui,test_strategic_live_road,test_strategic_arrival_report,test_strategic_map_approach_shelf`:

30 passed, 0 failed in 47.01s
Shard 0/1 (process 0): exit=0, summaries=1, passed=30, failed=0

`tools/lint.sh --jobs=1`: Lint: 1392 files clean (1390 unchanged since the last clean check).
