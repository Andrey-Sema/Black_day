extends SceneTree
## Legally paid Bellfoundry Garrison III + staffed forge + one optional hero vest.
## This uses the same story predecessor and town actions as the garrison armor test.
## --prepare-only verifies the signed source without claiming native support.
## No XP grant or second gear slot; optional mastery is attempted only when legal.
const Play = preload("res://tools/act1_play.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const Town = preload("res://src/sim/siege/siege_session_town.gd")
const Checked = preload("res://src/core/siege_checked_state.gd")
const HERO := 10
const SCENE := "bellfoundry"
const VEST_MARKER := 0x56455354
var generation := 110000


func _initialize() -> void:
	var prepare_only := "--prepare-only" in OS.get_cmdline_user_args()
	if (
		not prepare_only
		and (
			not NativeBridge.enabled
			or not NativeBridge.available()
			or SimRoute._session_version() != SiegeSession.VERSION
			or SiegeSession.VERSION < 91
		)
	):
		printerr("Matching owner, ABI91 or newer required; no old-library gameplay proof accepted")
		quit(1)
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var observations := []
	for gear: int in [HeroProgress.Gear.NONE, HeroProgress.Gear.VEST]:
		var row := _probe(db, gear, prepare_only)
		observations.append(row)
		print("BELL_GARRISON_VEST ", JSON.stringify(row))
	var a: Dictionary = observations[0]
	var b: Dictionary = observations[1]
	var a_hit: Dictionary = a.get("hit", {})
	var b_hit: Dictionary = b.get("hit", {})
	var good: bool = (
		a["status"] == "signed" and b["status"] == "signed"
		if prepare_only
		else (
			a["status"] == "passed"
			and b["status"] == "passed"
			and a_hit.get("packet") == b_hit.get("packet")
			and DataConvert.to_int(a_hit.get("loss")) > DataConvert.to_int(b_hit.get("loss"))
		)
	)
	print("Signed Bellfoundry combination: ", "passed" if good else "failed")
	quit(0 if good else 1)


# gdlint: disable=max-returns
static func _paid_state(db: GameDB, gear: int, row: Dictionary) -> CampaignState:
	var profile := Play.new(db)._story_from_predecessor(SCENE)
	row["renown_before"] = profile.renown(db.rules.keep, db.story)
	for rank: int in range(1, 4):
		if not profile.upgrade_keep(db.rules.keep, db.story, "garrison"):
			return null
	var state := profile.prepare(db, SCENE)
	if state == null or KeepWorks.rank(state.keep, "garrison") != 3:
		return null
	row["garrison_rank"] = KeepWorks.rank(state.keep, "garrison")
	row["renown_after"] = profile.renown(db.rules.keep, db.story)
	for building: String in ["house", "market", "smithy"]:
		if not state.working(building) and not state.build(db, building).is_empty():
			return null
	for slot: int in state.town_rules.smithy_crew_cap - state.smithy_crew:
		if not CampaignSmithy.crew(state, 1).is_empty():
			return null
	if not CampaignSmithy.full(state):
		return null
	row["forge_crew"] = state.smithy_crew
	var hero := PlayerCaptainRoster.squad_row(state, HERO)
	row["hero_xp"] = hero.get("xp")
	var gold := state.gold
	if gear != HeroProgress.Gear.NONE and not HeroProgress.equip(state, HERO, gear, db).is_empty():
		return null
	var price := HeroProgress.gear_cost(db, gear)
	if state.gold != gold - price:
		return null
	row["vest_cost"] = price
	row["gold_before_gear"] = gold
	row["gold_after_gear"] = state.gold
	var level := HeroProgress.level(DataConvert.to_int(hero.get("xp")), db.rules.progress)
	row["hero_level"] = level
	var mastery := HeroProgress.choose_mastery(state, HERO, "inspiring", db)
	if level >= db.rules.heroes.veteran_level:
		if not mastery.is_empty():
			return null
		row["mastery"] = "inspiring"
	else:
		if mastery != "The hero chooses a path at level %d." % db.rules.heroes.veteran_level:
			return null
		row["mastery"] = "level-ineligible"
		row["mastery_refusal"] = mastery
	if state.gold != gold - price or not state.audit().is_empty():
		return null
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	return state if state != null and state.verified and state.audit().is_empty() else null


func _probe(db: GameDB, gear: int, prepare_only: bool) -> Dictionary:
	var row := {"gear": gear, "status": "setup_failed"}
	var state := _paid_state(db, gear, row)
	if state == null or not CampaignBattle.begin(state, false):
		return row
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	if world == null:
		return row
	row["battle_seed"] = replay.rng_seed
	row["armor"] = world.supplies.armor
	row["keep_armor"] = world.supplies.keep_armor
	row["armor_word"] = Town.armor_word(world)
	if world.supplies.armor != 3 or world.supplies.keep_armor != 1 or row["armor_word"] != 49:
		return row
	var hero := world.get_squad(world.supplies.deployment[HERO])
	if hero == null or hero.hero_gear != gear or hero.members.size() != 1:
		return row
	if (
		hero.hero_mastery
		!= (
			HeroProgress.Mastery.INSPIRING
			if row["mastery"] == "inspiring"
			else HeroProgress.Mastery.UNDECIDED
		)
	):
		return row
	if prepare_only:
		row["status"] = "signed"
		return row
	return _play(state, replay, world, hero, gear, row)


func _play(
	state: CampaignState,
	replay: Replay,
	world: SimWorld,
	hero: SimSquad,
	gear: int,
	row: Dictionary
) -> Dictionary:
	var runner := SimRunner.new(world, false)
	generation += 1
	row["status"] = "native_refused"
	if not runner.begin_defense(state, generation):
		row["detail"] = SiegeRefusal.text()
		return row
	var snapshot := runner.live.owner.snapshot()
	var marker := PackedInt64Array([VEST_MARKER, hero.id, world.db.rules.heroes.vest_armor])
	row["status"] = "packet_mismatch"
	if (
		snapshot != Checked.new().capture(world, generation)
		or ((snapshot.slice(-3) == marker) != (gear == HeroProgress.Gear.VEST))
	):
		return row
	if not runner.live.enable_display(world):
		return row
	row["hit"] = _incoming(runner, hero, replay, gear)
	row["status"] = "hit_mismatch"
	if (row["hit"] as Dictionary).is_empty():
		row["last_tick"] = world.tick
		return row
	if gear == HeroProgress.Gear.NONE:
		row["status"] = "passed"
		return row
	generation += 1
	var problem := Verify.verify(state, replay, world, generation)
	if not problem.is_empty():
		row["status"] = "hit_replay_failed"
		row["detail"] = problem
		return row
	row["hit_replay"] = "verified"
	return _finish(runner, replay, state, row)


static func _incoming(runner: SimRunner, hero: SimSquad, replay: Replay, gear: int) -> Dictionary:
	var world := runner.world
	var soldier := hero.members[0]
	for tick: int in range(1, 2401):
		if tick == 2:
			var enemy := world.allied_squads(1)
			if enemy.is_empty():
				return {}
			var attack := AttackCommand.create(tick, PackedInt32Array([hero.id]), enemy[0].id)
			if not runner.queue_command(attack):
				return {}
			replay.record(attack)
		var hp := soldier.hp
		runner.start(1)
		var events := runner.collect()
		events.append_array(runner.live.take_display(world))
		if world.cpp_failed or soldier.hp <= 0 or world.tick != tick:
			break
		var hits: Array[SimEvent] = []
		for event: SimEvent in events:
			if event.type == SimEvent.Type.HIT and event.target_id == soldier.id:
				hits.append(event)
		if hits.size() != 1 or hero.carried_engine != -1 or hero.wall_section >= 0:
			continue
		if hero.guard_until > world.tick:
			continue
		var hit := hits[0]
		var raw := maxi(1, hit.amount - world.supplies.armor)
		var vest := world.db.rules.heroes.vest_armor
		var without := Champion.ward(world, soldier, hero.drill.endure(raw))
		var with := Champion.ward(world, soldier, hero.drill.endure(maxi(1, raw - vest)))
		if without == with:
			continue
		var loss := hp - soldier.hp
		if loss != (with if gear == HeroProgress.Gear.VEST else without):
			return {}
		return {"packet": [tick, hit.source_id, hit.amount, hit.critical], "loss": loss}
	return {}


func _finish(
	runner: SimRunner, replay: Replay, state: CampaignState, row: Dictionary
) -> Dictionary:
	var world := runner.world
	while world.tick < world.siege.assault_end + 2400 and world.get_winner() == SimWorld.NO_WINNER:
		runner.start(100)
		runner.collect()
		runner.live.take_display(world)
		if runner.last_tick_count <= 0 or world.cpp_failed:
			break
	row["status"] = "terminal_failed"
	row["tick"] = world.tick
	row["native_ticks"] = world.cpp_ticks
	row["winner"] = world.get_winner()
	if (
		world.cpp_failed
		or world.cpp_ticks != world.tick
		or runner.live.dropped != 0
		or not runner.live.stopped.is_empty()
		or world.get_winner() not in [0, 1]
		or not world.validate().is_empty()
	):
		return row
	generation += 1
	var problem := Verify.verify(state, replay, world, generation)
	if not problem.is_empty():
		row["status"] = "terminal_replay_failed"
		row["detail"] = problem
		return row
	row["terminal_replay"] = "verified"
	if not runner.live.settle(state, world) or not state.verified or not state.audit().is_empty():
		row["status"] = "settlement_failed"
		return row
	var reopened := CampaignCodec.decode(CampaignCodec.encode(state), world.db, false, true)
	if world.get_winner() == 1:
		# Terminal defeat is deliberately not a resumable campaign save.
		if state.phase != CampaignState.Phase.DEFEAT or reopened != null:
			row["status"] = "defeat_contract_failed"
			return row
		row["receipt_reopen"] = "correctly_refused_terminal_defeat"
	else:
		if reopened == null or not reopened.verified or not reopened.audit().is_empty():
			row["status"] = "receipt_reopen_failed"
			return row
		state = reopened
		row["receipt_reopen"] = "verified"
	var hero := PlayerCaptainRoster.squad_row(state, HERO)
	row["retained_hero"] = hero
	row["garrison_after"] = KeepWorks.rank(state.keep, "garrison")
	row["status"] = "retention_failed"
	if (
		row["garrison_after"] != 3
		or DataConvert.to_int(hero.get("gear")) != HeroProgress.Gear.VEST
		or (
			row["mastery"] == "inspiring"
			and HeroProgress.mastery(hero) != HeroProgress.Mastery.INSPIRING
		)
	):
		return row
	row["settlement"] = "verified"
	row["status"] = "passed"
	return row
