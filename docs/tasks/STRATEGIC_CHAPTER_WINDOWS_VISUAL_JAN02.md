# Actual Windows visual and native chapter evidence, 2 January

This is developer QA, not a released build, manual author acceptance or a
physical-phone/FPS measurement.

- Exact production source of draft #440: 70337619a8fd2776bf362d2968f11224aac5a352
  (tree 850dce4a8f45c0d747e44318d115710ee34ba714, 0.42.11).
- QA-only child: bdefae27b610020b129e47a24fcd4137a897d898 (tree
  c971bc7bdbf3abe7d1e31fe36c847396b186e666), exactly three workflow/harness
  files changed from the production source.
- [Windows visual workflow](https://github.com/Andrey-Sema/Black_day/actions/runs/53267009670)
  passed the candidate source guard, exact official Godot 4.7.2 import, native
  prologue and road generation, four renderer captures, PNG verification.
- [Raw PNG/log artifact](https://github.com/Andrey-Sema/Black_day/actions/runs/53267009670/artifacts/18452064587)
  21,712,262 bytes, SHA-256
  e4875964927f294d0bc5f62abe7d4b4b73d09a5081faaeabdf1f5284c1028f5d,
  downloaded and CRC/hash verified independently.

## What was actually captured

Renderer is Windows, GL Compatibility, OpenGL3 ANGLE on Microsoft's Basic
Render Driver (software Direct3D11). All 48 raw PNGs inspected for exact
dimensions, nonempty image data and expected UI state:

| Window | Raw frames |
|---|---:|
| 1920×1080 | 11 |
| 1280×720 | 11 |
| 740×380 | 13 |
| 390×740 | 13 |

At every size: authored opening story, decision preview, recorded outcome,
journal, friendly muster, selected river road/map, actual pending battle
retinue, explicitly labelled fixed training UI fixture, actual arrival
report/history/base. Compact sizes also show the separate resources tab and
numbered location list. Opening/closing this list checked same signed map
bytes, clock minute, selected destination and enabled confirmation.

The former unreadable scaled glyphs are fixed, including portrait retinue and
short dialogue; the actual 740×380 narrative precedes its smaller illustration,
so the full first story text and decision buttons are visible. The map's
place/mission icons are distinct, with original numbers. Modal background
material has a clean center; no smudged pattern in four actual sampled regions.
Portrait retinue has three full cards and a fourth partial row visible, with
confirmation remaining available.

## Real signed arrival (generated entirely on the Windows runner)

The harness first runs the authored battery prologue and northern road in a
fresh isolated QA profile, using native simulation, normal legal paid
preparations and verified receipts. No fabricated battle outcome, prewritten
save, or player profile is provided. Clone only that generated QA profile
(including the signing journal) for the four visual resolutions.

| Actual Windows battle | Result | Native ticks |
|---|---|---:|
| Prologue day 1 | held | 9,854 |
| Prologue day 8 | evacuated | 8,900 |
| road_bandits | won | 4,553 |
| river_watch | held | 6,000 |
| ridge_assault | won | 10,232 |
| quarry_stand | held | 7,200 |
| last_stand | lost, signed retreat | 4,680 |
| Total | seven actual battles | 51,419 |

Verified evacuation on day 8: 176 people (including 48 civilians), 4,129
gold and 30 powder. Arrival: day 5, minute 7080, 19 squads, 91 fit + 4 wounded,
1,254 gold and 30 powder, 8 decisions and 5 recorded verdicts. No dropped
road orders. This is a single scripted Light northern route, not a balance
judgment or a manual 60–90 minute chapter playthrough.

All four actual arrival screenshots use the same generated signed goal SHA
aa074f672d9cfe0256469b157c8f8861e7e4eb40f3fb04338f67a4e66343548d.
Opening the report, displaying history at scroll bottom, opening the base and
returning to map preserved that exact SHA (4/4). The artifact contains no
raw profile/save, only images and QA logs/summary.

## Known remaining visual issues in this exact capture

- On the background map at an achieved goal, the one-hour arrival estimate
  above "Цель главы достигнута" appears to contradict the arrival report.
  Source trace confirmed that it belongs to the witnessed pursuing enemy army
  (`StrategicMapRoad._sighting`), not to the player column. The threat estimate
  remains useful at the goal; the map owner clarifies its subject rather than
  suppressing enemy intelligence. Actual arrival state and report values are correct.
- Some narrow squad name rows wrap the final XP digit to a line; compact
  spin-box arrows could use more contrast. These do not obscure CTA or
  prevent the verified route.
- No real phone/touchscreen or user GPU, no interactive manual chapter test,
  no claim that ABI97 source QA is the later combined core build. A final
  runnable candidate must independently pass its own exact Windows export
  check after integration.
