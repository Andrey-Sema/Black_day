# Woyens: actual native rank separation and authored deployment receipts

Baseline 40a37e1, ABI100; exact candidate from K,
`exact101-candidate.patch` SHA256
76c891cb51c4cd911c4f102ce046968f60076a5bae5d0fc4a5fba650bbf9bfc7,
Linux debug binary SHA256
a98900f4439c29b053b3577f3738f258fd3a364870ce446e9e168b10a447e86b.

Independent fixed fixtures (not production balance): six marksmen per squad,
one rank, body radius11px, 14 squads per side. Test bodies and prices on a
fresh catalogue, exact native script rows, no test-mode troop gift, no
ordinary director purchases. At t20 the old C++ owner produced ~390px lateral
anchor frontage with same-side body centers overlapping 16.8–17.99px. Actual new
native positions and `BattleSnapshot` projected feet:

| Native tick | E frontage | N frontage | S frontage | Minimum inter-squad body clearance |
|---|---:|---:|---:|---:|
| 20 (first landing) |1328px|1162px|1162px|+12px E/N/S|
| 60 (+2s)|1328px|1162px|1162px|+12px E/N/S|
| 100 (+4s)|1328px|1162px|1162px|+12px E/N/S|

All 14 original squads per wall remained in the staged approach and really
advanced in the wall's direction (not stationary copied poses), correctly
faced their own wall, and had no clipped bodies. Every projected mark matches
the authoritative foot position. This is **headless native geometry**, not
a rendered visual judgment or a claim about the later fight at the wall.
Actual Windows frames at zoom0.65/1.05 are a separate QA checkpoint.

The mixed E/N/S fixture schedules overlapping due times with, on each side,
3 catapults, 14 crossbow squads, 14 rondashier squads, 3 ballistas.
A crowd cap700 admits all 588 bodies and 18 engines. Every newly landed
native group is checked against currently alive squads/machines for actual
ground center overlap. All nine catapults and nine ballistas arrived,
3 of each on each correct wall, no attack from the west escape route.
Paid receipts are monotonic and match precisely the actual row quantities;
same-side later row never overtakes earlier. Fixed total 22560 gold paid once.

Separate crowd100 fixture admits 16 complete six-body squads (96 bodies),
honestly defers the rest and holds 3360 gold spent stable over another100 ticks.

RED on ABI100: 0/2 (actual geometry overlap and exact-script/ballista admission
unavailable). GREEN on above ABI101: three formation/engine/crowd tests pass,
plus three purse tests and seven existing challenge tests = 13/13, 2.38s,
exit0. No engine or production data edits in this independent QA package.

`tools/lint.sh --jobs=1`: 1403 files clean on private ABI101 candidate (including tests).
