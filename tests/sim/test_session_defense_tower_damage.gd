extends TestCase
## The ordinary funded Bellfoundry campaign bought Castle V on its eighth morning.
## The native owner must use its already-encoded modifier, not merely let the day start.

const Defense = preload("res://src/sim/siege/siege_session_defense.gd")
const Towers = preload("res://src/sim/siege/siege_session_towers.gd")
const ReplayProof = preload("res://tools/act1_defense_replay.gd")
const FIXTURE := "res://tests/sim/fixtures/bellfoundry_d8_tower_damage.json"
const DIGEST := "07718b9eb2ee55c15065a0fbe551053172b38e126b073834395bbcd8e5d9d25e"


func test_earned_castle_doctrine_boosts_an_actual_native_tower_shot() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _load_dawn(db)
	if state == null:
		return
	assert_eq(state.day, 8)
	assert_eq(Doctrine.rank(state.doctrine, "castle"), 5)
	assert_eq(KeepWorks.rank(state.keep, "artillery"), 0)
	var source := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, source)
	var crowd := roundi(db.siege.number("tower_crowd_percent"))
	assert_eq(world.siege.tower_damage, 15)
	var packet := Towers.capture(world)
	if packet.size() < 19:
		fail("the earned artillery and its stock must be encodable")
		return
	assert_eq(int(packet[7]), crowd + 15)
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, 21601):
		fail("the native owner refused the earned Castle V morning")
		return
	var emitted := _first_crossbow_salvo(runner)
	assert_true(emitted, "C++ must publish an actual boosted arrow within the first wave")
	assert_eq(world.cpp_ticks, world.tick)
	assert_empty(world.validate())
	assert_eq(ReplayProof.verify(state, source, world, 21602), "")


func test_tower_bonus_does_not_admit_invalid_or_unknown_effects() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _load_dawn(db)
	if state == null:
		return
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	for invalid: int in [-1, 201]:
		world.siege.tower_damage = invalid
		assert_true(Defense.configuration(world, true).is_empty())
	world.siege.tower_damage = 15
	world.supplies.doctrine["hero_unknown"] = 10
	assert_true(Defense.configuration(world, true).is_empty())


func _first_crossbow_salvo(runner: SimRunner) -> bool:
	var world := runner.world
	var siege := world.siege
	var boost := roundi(siege.catalog.number("tower_crowd_percent")) + siege.tower_damage
	for _batch in 240:
		runner.start(8)
		runner.collect()
		if world.cpp_failed or not runner.live.stopped.is_empty():
			return false
		for shot: SiegeShot in siege.shots:
			if shot.team != 0 or shot.kind != SiegeShot.Target.AREA or shot.look != &"crossbow":
				continue
			for tower: SiegeTower in siege.towers.values():
				if (
					tower.profile.id == &"crossbow"
					and tower.point(siege.fortress).distance_squared_to(shot.origin) < 0.01
				):
					var base := tower.damage_value(siege.catalog)
					var spotted := TowerSupport.spotting(siege, tower).x
					var boosted := base * (100 + boost) / 100
					assert_eq(shot.damage, roundi(boosted * (1.0 + spotted)))
					return true
	return false


func _load_dawn(db: GameDB) -> CampaignState:
	var signed := FileAccess.get_file_as_string(FIXTURE)
	assert_eq(signed.sha256_text(), DIGEST)
	var state := CampaignCodec.decode(signed, db)
	if state == null or not CampaignBattle.begin(state, false):
		fail("the earned prepared Bellfoundry morning must start")
		return null
	return state
