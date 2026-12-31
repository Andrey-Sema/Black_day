# P8 small retinue/base UI

The package adds player controls to the strategic map and ordinary combat scene. StrategicCampaign remains the one authority for all persistent names, preparations, resources, recruitment, training, calendar and tactical results. No renderer frame writes a save. The map pauses while a modal is open; returning without confirmation changes neither gold nor deployment.

## Player-facing slice

- Before a fresh battle, choose at most five deployed companies and three reserve companies; remaining companies stay visible with the column, including wounded and surplus. An all-wounded squad cannot deploy. The planned gold/powder risk, actual treasury, per-source balance (carried or local stock) and authored caps are visible before confirmation. The saved plan goes to the native owner; Continue Battle resumes the existing signed operation without a second preparation. Changing the powder source cannot exceed that source's available stock.
- Companies have stable IDs, authored type/tier, experience, fit/wounded people, and strategic recovery dates. Names are optional player-entered text, explicitly saved through the facade, not invented canonical company names or writes on keystrokes. The confirmed selection is separate from renaming.
- An authorized friendly supply location has the actual paid replenishment option. An empty unfunded column is told to wait for real income/recovery, not given free troops. The experimental goal training location offers exactly the existing training building, one militia → swordsman branch, one authored price and equipment kit, experience threshold, calendar completion date, and disabled reasons. Recruitment-only sites do not show trainees or a building that is not there.
- On return, the signed native receipt supplies the actual number of hired local squads and original company result. P8 local hires do not enter the permanent roster. Surviving deployed companies show their retained names, tier, XP and wounds in the outcome, then the map. Defeat/retreat risk remains the exact P2 quote for the selected deployment, not the entire column.
- The author approved a **single provisional equipment kit** in the existing Reinhard lands warehouse (not a new place, not convoy cargo or a permanent balance decision). The UI shows the actual stock; no free equipment source is invented by this package. The funded QA fixture uses its own one equipment kit in that existing node.

## Verification

The UI cases use the **real ordinary battle scene and native owner** with short fixed test calendars and test funds, not production balance, fabricated results or a second simulator.

- P8 native UI: choose five/three out of ten actual companies; confirm 83 gold and five powder from the local account; stable renamed company and two real replayable HUD commands across two native battles; exact selected reserve and source; unchanged surplus; actual XP on the result and map; paid training start and one equipment debit; actual calendar completes training with same stable name/ID/XP, only wounds due by that date heal. The second already experienced militia's training is explicitly refused for lack of a second kit and its button is disabled.
- Native chosen-risk loss: one deliberately deployed company, reserve and surplus retained; genuine defeat quote, retry same purse and no withdraw, second defeat and token-confirmed retreat. Actual losses are from the committed contribution, not from reserve companies.
- Empty zero-gold UI: cannot march into a battle before acquiring actual affordable replenishment, wait on the real calendar, arrive at a controlled friendly river post, pay its actual recruit quote, obtain one legal deployed company while the original battle is still waiting.
- Preparation panel bounds: synthetic safe layouts 1920×1080, 1280×720, 704×344; actual Godot touch-to-mouse confirm at the narrow layout, over-cap blocked, source changes clamp powder, fit-zero and locked deployment unavailable. Base back button inside the simulated notched 740×380 safe rect.
- Paid-hire dispersal is covered by the core's native QA assault fixture: a genuine local militia hire, 100 exact gold spent with hired survivors and no permanent IDs gained. The two currently authored road fights are ordinary defense, not a newly invented midfight hire feature.
- Previous ordinary title/prologue, map and native P2 tests remain regression cases. P2's fixture explicitly disables the optional P8 section; P1 confirms the plan if the default chapter enables it.

### Exact command results

Pinned Godot 4.7.2; shared M1 `17868c2`, pure base cherry-pick `2ea0566` and exact final core `342d2c949d028a5c6b8385dfd1edf4bd5937ed42` (every copied core file's git blob verified), plus these UI paths. The combined worktree's authored/default strategy data is still M1; the P8 UI/core tests enable the explicit funded QA data, while P0 owns the approved production data and integrated smoke.

- `godot --headless --path . --import`: exit 0; no script errors.
- `tools/lint.sh --jobs=2`: **1331 files clean**.
- `tools/run_tests.sh --filter=sim/test_strategic_retinue_ui,sim/test_strategic_retinue_panel,sim/test_strategic_retinue.gd,sim/test_strategic_base.gd,sim/test_strategic_map_screen,sim/test_strategic_battle_ui,sim/test_game_menu,sim/test_story_assault_ui,sim/test_held_frames --jobs=1`: **40 passed, 0 failed in 91.78 s**, process exit 0. Four P8 UI cases, 13 exact core/base cases (including paid assault hire and real selected wounds), 23 prior UI/ordinary cases. The P2 injected refusal has the existing expected error marker, not a real engine failure.
- `godot --headless --path . res://tools/strategic_play.tscn` on the provisional combined tree with legacy/default M1 data: 3/3 difficulties reached goal day 8, same two native battles at 6000/7200 ticks. P0 will rerun this with the final authored P8 preparation data included.

## Not verified

The final P0 integrated build and CI are the required merge gate. No actual rendered screenshot, physical phone run, Windows/device performance measure or human 60–90 minute playthrough is claimed. Xorg does not run in the available environment. These touch/layout checks are synthetic headless input and logical geometry. We have not expanded the five places, building count, training paths, P5 or P6. The author's actual review of milestone 2 still determines whether work may continue.
