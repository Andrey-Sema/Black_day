extends SceneTree
## Actual town action: the command seal replaces a steel vest. No multi-slot mutation.
## Run only on the matching owner with the signed gear contract.
const Verify = preload("res://tools/act1_defense_replay.gd")
const RAVEN := "res://tests/sim/fixtures/raven_keep_d3_morning.json"
const HERO := 10
const MARKER := 0x56455354
var generation := 108000


func _initialize() -> void:
	if (
		not NativeBridge.enabled
		or not NativeBridge.available()
		or SimRoute._session_version() != SiegeSession.VERSION
	):
		printerr("Matching native owner unavailable")
		quit(1)
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var failures := 0
	for replace: bool in [false, true]:
		var row := _probe(db, replace)
		print("GEAR_TRANSITION ", JSON.stringify(row))
		if row["status"] != "passed":
			failures += 1
	print("Gear slot transition: %d/2 matched" % (2 - failures))
	quit(1 if failures else 0)


static func _state(db: GameDB, replace: bool, row: Dictionary) -> CampaignState:
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(RAVEN), db, false, true)
	if state == null or not state.verified or not state.audit().is_empty():
		return null
	row["before_gold"] = state.gold
	var vest := HeroProgress.gear_cost(db, HeroProgress.Gear.VEST)
	var seal := HeroProgress.gear_cost(db, HeroProgress.Gear.SEAL) if replace else 0
	if (
		not HeroProgress.equip(state, HERO, HeroProgress.Gear.VEST, db).is_empty()
		or not HeroProgress.choose_mastery(state, HERO, "inspiring", db).is_empty()
		or (replace and not HeroProgress.equip(state, HERO, HeroProgress.Gear.SEAL, db).is_empty())
		or state.gold != DataConvert.to_int(row["before_gold"]) - vest - seal
	):
		return null
	row["after_gold"] = state.gold
	row["paid"] = [vest, seal]
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	if state == null or not state.verified or not state.audit().is_empty():
		return null
	if not CampaignBattle.begin(state, false):
		return null
	return state


func _probe(db: GameDB, replace: bool) -> Dictionary:
	var row := {"replacement": replace, "status": "setup_failed"}
	var state := _state(db, replace, row)
	if state == null:
		return row
	var fixture := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, fixture)
	if world == null:
		return row
	var hero := world.get_squad(world.supplies.deployment[HERO])
	var gear := HeroProgress.Gear.SEAL if replace else HeroProgress.Gear.VEST
	if (
		hero == null
		or hero.hero_gear != gear
		or hero.hero_mastery != HeroProgress.Mastery.INSPIRING
	):
		return row
	row["battle_seed"] = fixture.rng_seed
	row["gear"] = int(gear)
	var runner := SimRunner.new(world, false)
	generation += 1
	row["status"] = "native_refused"
	if not runner.begin_defense(state, generation):
		row["detail"] = SiegeRefusal.text()
		return row
	var marker := PackedInt64Array([MARKER, hero.id, db.rules.heroes.vest_armor])
	var has_vest := runner.live.owner.snapshot().slice(-3) == marker
	row["native_vest_effect"] = has_vest
	row["status"] = "equipment_mismatch"
	if has_vest == replace:
		return row
	return _simulate(runner, hero, state, fixture, replace, row)


func _simulate(
	runner: SimRunner,
	hero: SimSquad,
	state: CampaignState,
	fixture: Replay,
	replace: bool,
	row: Dictionary
) -> Dictionary:
	var w := runner.world
	var tick := w.db.rules.morale.check_ticks
	runner.start(tick)
	runner.collect()
	var morale: Array[int] = []
	for ally: SimSquad in w.allied_squads(0):
		morale.append(ally.resolve)
	row["t20_morale"] = morale
	row["status"] = "morale_mismatch"
	if w.tick != tick or w.cpp_ticks != tick or morale != [129, 235, 118, 118, 160, 160]:
		return row
	var rally := HeroCommand.create(tick + 1, hero.id)
	row["status"] = "rally_mismatch"
	if not runner.queue_command(rally):
		return row
	fixture.record(rally)
	runner.start(1)
	runner.collect()
	var rules := w.db.rules
	var cooldown := (
		rules.heroes.seal_cooldown_ticks if replace else rules.heroes.ability_cooldown_ticks
	)
	cooldown = DoctrineDrill.cooldown(
		w, hero, HeroProgress.cooldown(rules.progress, hero.hero_level, cooldown)
	)
	row["ready"] = hero.support_ready
	row["tick"] = w.tick
	if (
		w.tick != tick + 1
		or w.cpp_ticks != w.tick
		or hero.support_ready != w.tick + cooldown
		or hero.rally_until != w.tick + rules.heroes.guard_ticks
		or runner.live.dropped != 0
		or w.cpp_failed
		or not w.validate().is_empty()
	):
		return row
	generation += 1
	var problem := Verify.verify(state, fixture, w, generation)
	row["replay"] = "verified" if problem.is_empty() else problem
	row["status"] = "passed" if problem.is_empty() else "replay_failed"
	return row
