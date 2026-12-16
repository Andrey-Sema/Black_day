# First-day Raven courtyard: final integrated test gate

Port the bounded #233 experiment (eca9650), not the rest of its stack. A
Raven Keep reserve battle can include the market and warehouse, or the exact
base-level six-building courtyard plus warehouse. Other layouts, unusual
stock, upgrades, missing sites, nonstandard armor/buildings, unofficial scene
sources, raids with this courtyard, and other day/front setups keep their
previous admission rules or fall back before tick one. Levels, prices, default
solver choice, and save format have not changed.

The owner negotiates `courtyard_buildings_version() == 1`; full courtyard also
needs `courtyard_buildings_max_sites() == 6`. Its extra data is framed with
negative discriminator -23301, version, length, unchanged legacy defense data,
and a separate known type/length/record. Malformed or unknown records are
rejected; old libraries do not receive them. Render projection updates physical
building HP and sabotage identities without rerunning combat. The legacy
day-two yard, terminal receipt and checked-state encoding stay intact.

## When the integrated candidate is ready (not yet run)

~~~sh
godot --headless --path . -s res://tests/run_tests.gd -- --filter=sim/test_session_defense_raven_town --require-native --require-courtyard
godot --headless --path . -s res://tests/run_tests.gd -- --filter=sim/test_session_defense_raven_town --no-native
~~~

- Day 1: market, and full town with 0/1/2 smithy workers, cloned from
  StoryCodec; compare t0–40 and signed save/resume from normal battle.
- Real morning purchases through the campaign control; compare a longer
  staffed #233 fight, an independently generated Day 1 result, damage and
  sabotage order, medic/infirmary treatment, two settlers and duplicate
  refusal, then load the resulting Day 2 through the actual campaign.
  Record where the Day 2 owner declines; repeating Day 1 admission is not
  assumed. Run the legacy day-two fixture from test_session_defense.gd and
  check identical receipts and handling of its existing forge yard.
- Stock v22 and market-only courtyard owners: test distinct fail-closed
  admission for full town; on a stock library omit require-courtyard.
  Test duplicate/overlapping plots; unsupported levels; exact packet tag
  and size corruption; named target IDs out of range and repeated snapshots.
- Integrated field/Rally: preserve field preoffer and notice 23; the town
  owner still reads old defense packets. Market + barracks in the supported
  complete court -> Rally for a naturally fleeing squad -> signed replay,
  preserving the extra rally from barracks and a single notice.

### Narrow Rally integration fragment (apply only in the combined branch)

Rally and town have independent capabilities. In `Core::hero_rally`, use
`team_rally_limit(ally.team)` in place of the standalone rally-limit and
attacker-permission condition (zero already means no attacker rally).
Keep death, broken, undead, radius, and support-ready checks. In
`Care.configure_rally`, only waive its defender barracks fallback if the actual
world is the admitted full court and the matching owner advertises both
courtyard capabilities. Use `Town.full_court(w, kernel)`; never infer the extra limit merely because a name is present. No changes to separate
field offer/recall markers; retain the independent guards for those cases.

In the combined GDScript `SiegeSession` keep the third `kernel` argument to
`Defense.encode`, and both the enclosing legacy bootstrap call and the subsequent
`Care.configure_rally` check before exposing the session.
