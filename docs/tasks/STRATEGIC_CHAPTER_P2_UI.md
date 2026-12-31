# P2: ordinary battle presentation on the strategic road

## What a player can do

- The experimental title entry starts an isolated named prologue; it does not launch the developer prototype with a default army or treasury. A verified evacuation opens the road with only its manifest, and subsequent title visits reopen that same slot. A verified held ending has a dedicated ending placeholder, not an ordinary Act I unlock.
- Before the final evacuation day, choose and explicitly load gold and powder in their two resident companies. Returning from the dialog changes nothing; zero is valid. The native result is the sole authority on which cargo and people arrive.
- Enter the map's pending operation in the ordinary combat scene. Its runner, world, state and replay are borrowed from the one admitted StrategicCampaign owner. Tactical orders go through the facade and are recorded once. Neither the ordinary campaign settlement nor its local profile/save owns this battle.
- Use the ordinary tactical HUD; pause and save to return to the map, then continue the same committed native pin. Prior to the first tick only, recall an untouched battle (if the facade authorizes it). Native refusal is shown and reported; restore the last verified checkpoint. No reserve-engine strategic receipt.
- On a native victory, see returned purse, original company results, ownership and recovery days; return to the map. On defeat see the durable quote before deciding: native spent/lost and extra retreat loss separately, current day, total people returned, per-company fit/wounded return. Retry from the same committed day; retreat applies only the confirmed token. The earlier days and campaign reserve are not reset or debited again.

## Verification (Linux, pinned Godot 4.7.2)

The combined working tree uses P3b `77d8130` and the exact P2 core commit `860db79` with the UI paths only added. No changes to C++ / ABI, normal campaign data, or old saves.

- `godot --headless --path . --import`: exit 0, no script errors.
- `tools/run_tests.sh --filter=sim/test_strategic_battle_ui --jobs=1`: **4 passed / 0 failed**, exit 0, 59.27 s. Actual production title + cargo button; exact borrowed native owner, tactical command once, save, new actual scene and disk reopen, native result and return; injected renderer-facing refusal with genuine committed checkpoint recovery; actual two native defeats with same-purse retry and final quote-confirmed retreat; genuine native evacuation hands off both loaded companies (fixed test gold 745/powder 11), exact survivors and signed manifest, title reopens it. The injected refusal is deliberately marked EXPECTED_IN_TEST; it is not a measured engine fault. Test balances and shortened calendars are fixtures, not changes to production.
- Adjacent actual scenes: 19 assertions passed across ordinary menu, P1 map, held frames, and ordinary assault UI. An intermediate run also had a fixture parse warning; that test script was corrected and passed above.
- `godot --headless --path . res://tools/strategic_play.tscn`: exit 0; three difficulty levels each reached the goal after the two genuine native battles (river_watch tick 6000, quarry_stand tick 7200, day 8).
- `tools/lint.sh --jobs=2`: 1319 clean on combined tree, latest source recheck before commit.

## Not verified / not part of this package

Actual graphical screenshots at 1280x720, 1920x1080, and mobile: unavailable. This environment has headless Godot; Xorg cannot establish listening sockets. P1 synthetic touch and safe-area layout tests are not physical Android or rendered image verification. No visual or performance score is claimed. Whole authored prologue with uninterrupted human play, physical Windows and Android devices, and full integrated CI are not claimed; P0 owns the integrated full gate. The P2 UI test exercises a shortened real-native fixture for the signed evacuation and a short real-native road fight, not the complete chapter length.

The secret ending screen has placeholder text because the author owns the ending. Exact cash rewards and future caps, open names, and P8/P5/P6 content are outside P2.
