# F9 0.37.5 — Linden Gate, day 1, Windows Release

Two new manual F9 captures from the player's installed main build, 2026-12-24 22:37:28 and 22:41:30 Kyiv. Build 0.37.5, exact commit `0c887bbe8fc75f9a8f6e0fd2fb3ed92c606bb02d`, native siege ABI 79 expected/built; RX 9070 XT, 2560×1440, GL compatibility, 200 Hz, release. Seed 2581, mission `linden_gate`, replay setup_id `commander_assault`. This is NOT the previous 0.37.2 / ABI 77 evidence.

## Priority for Claude: rejected player orders

Both reports are from the same battle (generation 153). 46 captured command attempts total, 41 rejected, 5 queued:
- 22:37: 6 single-squad MOVE attempts at observed ticks 918–1006 (squads 53,55); 3 ATTACK queued.
- 22:41: 26 MOVE and 7 FORM_LINE rejections, predominantly the selection [42,45,46,51,53], later [42,45,46,51]; 2 siege operation 5 rejections (squad 39, target 10, observed ticks 4041 and 4054); one ATTACK and one SIEGE queued.
- See `commands.csv` for every event, requested versus observed tick, exact selection, target and coordinates. These are observed UI/bridge results, not proof that the C++ core itself rejected each command. Reproduce using replay and flight, trace the first refusing predicate, distinguish formation placement/ownership/dead members/unsupported command from actual native rejection. Do not relax validity checks blindly.

## Native ownership and performance

| Capture | 300s mean FPS | GPU mean ms | simulation mean tick ms | sampled peak live units | largest readable frame |
|---|---:|---:|---:|---:|---:|
| 22:37:28 (active report, tick1113) | 347.28 | 1.15 | 0.16 | 483 | 213.221 ms |
| 22:41:30 (after day 1, tick0) | 269.26 | 1.15 | 0.15 | 324 | 91.893 ms |

These are **mixed-window report metrics, not validated active-battle A/B**, and the second capture includes an intentional 30 FPS cap. F9 comparison says camera_moved / mixed_battle; no valid standardized comparison sample. Flight frames are stored with sampling strides; peaks are observed sampled live units, not a guaranteed absolute peak. At 22:37 native running, cpp_ticks=1428 in the report timing aggregate, native tick paces at 20Hz; log confirms C++ took Linden Gate at 22:35:49 in 38 ms. The long frame at battle tick1 is 213.221 ms with 181.460 ms sprites CPU; prior tick0 frame 94.148 ms has campaign 66.287 ms. 22:41 same battle ended at tick4057 winner0, then NIGHT. Report snapshot naturally states the campaign is in another phase, native not_running, cpp_ticks=0 for the current phase; the flight still contains 14,235 sampled native_live frames with tick>0 from earlier in the battle. **Do not interpret the night snapshot as an admission failure during the combat.** At the end transition worst readable frame 91.893 ms with campaign 55.472 ms. First flight contains 25 campaign transitions/context records and 13 campaign requests; do not assert causation or one-to-one fortify without checking event kinds.

## Files and provenance

- Two F9 JSONs with replay, original base64+gzip+json flight payload exactly preserved; only local account home-path prefix replaced with `<USER_HOME>` (3 and 4 substitutions respectively). No other game fields changed. Original files on PC are untouched.
- Two original `_perf.txt` sidecars.
- `summary.csv`: report metadata and flight counts. `commands.csv`: all 46 command attempts. `source-hashes.csv`: original and published SHA-256 for JSON files.
- No implementation changes. Keep previous 0.37.2 evidence separate.
