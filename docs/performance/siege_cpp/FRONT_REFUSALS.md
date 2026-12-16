# Remaining authored defense fronts at the two-officer slice

This is a list of **refusals**, not predicted speed or campaign coverage.
The input for each row is the day-one story opener, not a tactical test map.
The predecessor path follows the first incoming edge in story order back to Raven
Keep. Prepare the story profile, round-trip it through StoryCodec, start the battle,
and rebuild BattleSetup from the CampaignBattle scenario. Fields below are from
that world before stepping. The rightmost column records whether the map also
contains a water obstacle.

At the opt-in Day boundary, only the explicitly supported campaign routes are
allowed. Even when invoking SiegeSession._begin_defense with ordinary_trial=true,
the first failed native configuration check for all 37 below is the active-front
predicate in siege_session_defense.gd. Of the 38 front starts only Iron Pass
satisfies the separate Empire/pass/plain/winter/sortie contract. Its objective camp,
entry gate, faction roster and doctrine cannot simply be reused on the other 37.

First mismatch inside _empire_sortie in guard order: **22 faction, 14 terrain,
1 layout**. These are disjoint first failures. Removing one check would be
incorrect: **20** also require water movement, **30** are oathbound (other
officer orders/late reinforcements included), and the objective, weather,
terrain and formation may all differ. A plain oathbound pilot does not prove
the front versions. Retain GDScript for every row until each individual route
has native commands, per-tick parity, a replay witness and matching settlement.

| Story ID | Seed | First mismatch | Faction | Terrain | Layout | Weather | Objective | Difficulty | Water |
|---|---:|---|---|---|---|---|---|---|---|
| bracken_rise | 9274 | faction | barons | pass | plain | wind | evacuate | veteran | no |
| orchard_camp | 11582 | faction | barons | plain | hill | rain | boss | veteran | no |
| hollow_bank | 12159 | faction | horde | ford | plain | night | boss | veteran | yes |
| chalk_port | 12736 | terrain | empire | port | river | wind | sortie | veteran | yes |
| silver_quay | 13890 | faction | beasts | port | plain | fog | evacuate | veteran | yes |
| hushed_gates | 15044 | terrain | empire | ford | plain | rain | commander | veteran | yes |
| broken_belfry | 15621 | faction | undead | pass | plain | fog | boss | veteran | no |
| river_ash | 16198 | faction | beasts | ford | plain | wind | evacuate | oathbound | yes |
| troll_causeway | 17352 | faction | beasts | ford | plain | rain | sortie | oathbound | yes |
| crown_gate | 18506 | faction | undead | plain | double | night | hold | oathbound | no |
| last_ember | 19083 | faction | beasts | pass | plain | clear | boss | oathbound | no |
| tarn_bridge | 40137 | terrain | empire | ford | river | rain | gates | oathbound | yes |
| ferrymen_bank | 40334 | terrain | empire | ford | river | fog | evacuate | oathbound | yes |
| tarn_mill | 40728 | terrain | empire | plain | plain | rain | well | oathbound | no |
| floodgate_watch | 40925 | terrain | empire | ford | river | night | gates | oathbound | yes |
| tarn_orchards | 41319 | terrain | empire | plain | plain | clear | hold | oathbound | no |
| tarn_crossroads | 41516 | terrain | empire | plain | double | wind | sortie | oathbound | no |
| last_lock | 41910 | terrain | empire | ford | double | clear | commander | oathbound | yes |
| fen_lantern | 43137 | faction | undead | ford | river | fog | hold | oathbound | yes |
| reed_refuge | 43334 | faction | undead | ford | river | night | evacuate | oathbound | yes |
| silt_well | 43728 | faction | undead | plain | plain | night | well | oathbound | no |
| fen_bell | 43925 | faction | undead | ford | double | rain | gates | oathbound | yes |
| black_sluice | 44319 | faction | undead | ford | river | rain | hold | oathbound | yes |
| fen_sunken_road | 44516 | faction | undead | ford | river | fog | sortie | oathbound | yes |
| fen_pale_bastion | 44910 | faction | undead | plain | double | night | boss | oathbound | no |
| saltbreak_pier | 46137 | terrain | empire | port | river | wind | gates | oathbound | yes |
| harbor_refuge | 46334 | terrain | empire | port | river | fog | evacuate | oathbound | yes |
| tidevault | 46728 | terrain | empire | port | double | rain | well | oathbound | yes |
| shale_beacon | 46925 | layout | empire | pass | hill | wind | hold | oathbound | no |
| cargo_wall | 47319 | terrain | empire | port | double | wind | gates | oathbound | yes |
| storm_breakwater | 47713 | terrain | empire | port | double | wind | commander | oathbound | yes |
| dawn_outwork | 49137 | faction | horde | pass | hill | clear | hold | oathbound | no |
| snowbound_road | 49334 | faction | horde | pass | hill | winter | evacuate | oathbound | no |
| burnt_gatehouse | 49728 | faction | horde | plain | double | wind | gates | oathbound | no |
| ashwatch_pass | 49925 | faction | horde | pass | hill | fog | hold | oathbound | no |
| hearthward | 50319 | faction | horde | plain | double | winter | well | oathbound | no |
| dawn_citadel | 50713 | faction | horde | pass | double | clear | boss | oathbound | no |

## Follow-up: Bracken Rise

The table above is the original first-refusal audit, not the current allowlist.
After Chalk Port, Hushed Gates and Bracken Rise the front-only assertion in
`test_session_defense_iron.gd` exercises 4 distinct admissions and 34 refusals
(21 other factions, 12 other terrains, 1 other layout). Among those refusals
18 also involve water and 30 are oathbound. A plain veteran ring with no front
does not prove those cases.

The Barons test starts the day-one campaign through StoryCodec, seed 9274,
no player commands. The owner independently rolls the war captain and spends
east/west gold (2550/1150, 5000/2460, 7670/3760) with A, line and T formations.
Two groups of eight refugees move from the bays next to the eastern gate
towards the keep. They are not pre-awarded, fighting defenders, or part of
the king's relief. First two across at t495; 5 at the real t520 scene save;
15 at t598 and all 16 at t599. The day still ends in defeat at t3185.
The oracle checks every state, including captain readiness, then settlement
and duplicate refusal. Invalid evacuation totals, a missing total, and
victory before the minimum are rejected. The test does not establish a
winning playthrough, sufficiency of evacuation alone, or generic Barons,
weather, arbitrary orders, alternate profiles or arbitrary later-day support.
