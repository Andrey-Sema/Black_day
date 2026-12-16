# Acts I–III: Captain's Rally integration gate

The only hero in the live player roster is the captain (General). The marshal and
warden definitions and their ability text are retained for legacy content and the
hero lab, but they are not selectable player offers and the campaign does not
deploy them. Never use them in a fabricated story roster to claim coverage.

## What the owner takes

On an otherwise admitted imported combat front from Acts I–III, the owner gets
the one deployed captain from the **actual** roster (defense team 0, expedition
team 1) and the normal command cooldown, radius and duration. The extension
negotiates `captain_rally_version() == 2` and calls its private boot-time
`configure_captain_rally` before binding the display or stepping. Missing or
incompatible capability, a different or additional hero, or an unsupported
extra-rally garrison causes normal GDScript fallback before tick one. No native
decision changes branches after tick one. No older wave/Care packet field,
owner ABI v22, snapshot field or saved HeroCommand changes. Rally uses opcode
32 and notice 22; no conflicting use of the field-wall teardown notice 23.

Name alone cannot establish support: the ordinary live allowlist, roster,
actual front, buildings/fieldworks, movement, difficulty/oaths, replay config
and any other existing admission rule all still apply. The rollout does not
relax these or add a new hero. Non-imported sessions and Acts IV+ retain the
previous admission contract. The prior draft Raven-only implementation is not
a compatible substitute for the combined build.

## Final verification only (not yet run)

| Entry | Scope checked |
| --- | --- |
| Raven Keep, I | Actual HUD, near/far + wall level, single-use cooldown, refused packets, t13 snapshot and signed resume |
| Salt Road, I | Same gate with the existing barn trailer intact |
| Ridge Pass, I | Actual expedition team 1 hero, reject enemy ID, same cooldown/projection/save |
| Ash Citadel, II | Otherwise admitted veteran defense through the same HUD and signed save |
| Iron Pass, III | Otherwise admitted faction defense through the same HUD and signed save |

Run the focused signed HUD gate on linked extension with the final integrated
candidate, then run the GDScript reference. Don't drop the require-rally flag for
a native coverage claim.

~~~sh
godot --headless --path . -s res://tests/run_tests.gd -- --filter=sim/test_session_defense_raven_rally --require-native --require-rally
godot --headless --path . -s res://tests/run_tests.gd -- --filter=sim/test_session_defense_raven_rally --no-native
~~~

Controls for the final pass: use a stock v22 library with no Rally capability
and the same filter (without require-rally) to verify pre-tick fallback. Use
normal play or existing authored fixtures to get a real *routed* friendly
squad inside the captain radius on each side, and compare rally count, shock,
return-to-post/advance, expired ability re-use and one notice per recalled squad
with GDScript. Also cover the same command on an otherwise admitted raid if the
captain is deployed, and one mixed-order rejection that doesn't erase a preceding
accepted order. These are additional acceptance checks, not cases passed or
scenarios automatically admitted by the code.
