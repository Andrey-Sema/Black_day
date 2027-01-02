extends TestCase
## Split prologue lifecycle, independent of the author's new exact-wave balance.
## The three-day native fixture uses its own short, weak authored columns.

const FIRST := StoryCatalog.FIRST_WOYENS
const SECOND := StoryCatalog.SECOND_WOYENS
const LEGACY := StoryCatalog.LEGACY_WOYENS
const RUN := "woyens_split_route_fixture"
const Lean = preload("res://tests/sim/lean_enemy.gd")

var _generation := 66701


func _db() -> GameDB:
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var opening: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StoryCatalog.PROLOGUE_PATH)
	)
	var legacy: Dictionary
	for row: Dictionary in opening["entries"]:
		if row["id"] == LEGACY:
			legacy = row
			break
	var first := legacy.duplicate(true)
	first["id"] = FIRST
	first["name"] = "The first siege of Woyens"
	first["seed"] = 84103
	first["days"] = 3
	first["calendar"] = [_terms(1), _terms(2), _terms(3)]
	var second := legacy.duplicate(true)
	second["id"] = SECOND
	second["name"] = "The second siege of Woyens"
	second["seed"] = 84104
	second["days"] = 3
	var ending := _terms(3)
	ending.merge({"exit_at": 2, "share": 50, "grace": 10, "residents": 2})
	second["calendar"] = [ending]
	opening["strategic_sieges"] = [first, second]
	db.story = StoryCatalog.parse(
		FileAccess.get_file_as_string(StoryCatalog.PATH), db, JSON.stringify(opening)
	)
	assert_true(db.story.errors.is_empty(), str(db.story.errors))
	return db


func _terms(day: int) -> Dictionary:
	return {
		"day": day,
		"clock": 60,
		"vanguard": 0,
		"crowd": 100,
		"marches": [{"at": 55, "from": "east", "kind": "militia", "men": 8}]
	}


func _decline_optional(profile: StoryProfile, db: GameDB) -> void:
	for id: String in ["bruno_drill", "gang_hunt", "caravan"]:
		assert_true(profile.decline(db.story, id))


func _flow(db: GameDB, run: String = RUN) -> StoryFlow:
	var flow := StoryFlow.new()
	flow.options = GameOptions.new()
	flow.options.challenge = -1
	flow.bind(db)
	assert_true(flow.enable_strategic_prologue(run), flow.notice)
	return flow


func _deploy(flow: StoryFlow, campaign: CampaignFlow, id: String) -> bool:
	flow.request("deploy", id)
	return flow.process(campaign)


func _fight(flow: StoryFlow, campaign: CampaignFlow, db: GameDB) -> bool:
	if not campaign._advance(null):
		return false
	var state := campaign.state
	assert_eq(state.phase, CampaignState.Phase.ASSAULT)
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	_generation += 1
	if not runner.begin_defense(state, _generation):
		fail(SimRoute.refusal(world, true))
		return false
	for i in 100:
		if runner.live.winner != SimWorld.NO_WINNER or not runner.live.stopped.is_empty():
			break
		runner.start(20)
		runner.collect()
	assert_eq(runner.live.stopped, "")
	assert_eq(runner.live.winner, 0, "real native victory, no synthetic winner")
	if not campaign.process(world, null, runner.live):
		return false
	flow.sync(state, true)
	return runner.live.winner == 0


func test_new_strategic_route_and_ordinary_legacy_route_are_distinct() -> void:
	var db := _db()
	var ordinary := StoryProfile.new()
	_decline_optional(ordinary, db)
	assert_eq(ordinary.prologue_scene(db.story), LEGACY)
	assert_true(ordinary.available(db.story, LEGACY))
	assert_false(ordinary.available(db.story, FIRST))
	assert_false(ordinary.available(db.story, SECOND))
	var legacy := ordinary.prepare(db, LEGACY)
	assert_true(legacy != null)
	if legacy != null:
		assert_eq(legacy.duration, 8)
		var copy := StoryCodec.decode(StoryCodec.encode(ordinary), db)
		assert_true(copy != null and copy.battle.story_id == LEGACY)

	var strategic := StoryProfile.new()
	strategic.strategic_prologue = true
	_decline_optional(strategic, db)
	assert_eq(strategic.prologue_scene(db.story), FIRST)
	assert_false(strategic.available(db.story, LEGACY))
	assert_false(strategic.available(db.story, SECOND))
	assert_true(strategic.prepare(db, SECOND) == null, "cannot skip the first siege")
	var first := strategic.prepare(db, FIRST)
	assert_true(first != null and first.strategic_prologue and first.duration == 3)
	if first == null:
		return
	assert_true(StoryCodec.decode(StoryCodec.encode(strategic), db) != null)

	# A malformed signed fixture that jumps to the second is still not a valid
	# route. A valid seal alone does not authorize changing the scene history.
	var wrong := StoryProfile.new()
	wrong.strategic_prologue = true
	_decline_optional(wrong, db)
	wrong.prologue_done.append(SECOND)
	assert_true(StoryCodec.decode(StoryCodec.encode(wrong), db) == null)
	assert_true(StoryOperationCargo.is_mission(LEGACY))
	assert_true(StoryOperationCargo.is_mission(SECOND))
	assert_false(StoryOperationCargo.is_mission(FIRST))


func test_actual_first_native_victory_carries_same_castle_and_requires_signed_predecessor() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _db()
	BattleSave.remove(StoryFlow.STRATEGIC_DIRECTORY % RUN)
	var flow := _flow(db)
	for id: String in ["bruno_drill", "gang_hunt", "caravan"]:
		flow.request("decline", id)
		flow.process(CampaignFlow.new())
	var campaign := CampaignFlow.new()
	campaign.db = db
	assert_true(_deploy(flow, campaign, FIRST), flow.notice)
	if campaign.state == null:
		return
	assert_eq(campaign.state.build(db, "market"), "")
	flow.sync(campaign.state, true)
	for day in range(1, 4):
		assert_eq(campaign.state.day, day)
		assert_false(SceneCalendar.quiet(campaign.state))
		assert_false(StoryOperationCargo.choose(campaign.state, 0, 0))
		if not _fight(flow, campaign, db):
			fail("authored first day %d did not hold" % day)
			return
		assert_eq(flow.strategic_ending(), "", "first siege is never the secret ending")
		if day < 3:
			assert_eq(campaign.state.phase, CampaignState.Phase.NIGHT)
			assert_true(campaign._advance(null))
			flow.sync(campaign.state, true)
	var before := campaign.state
	assert_eq(before.phase, CampaignState.Phase.VICTORY)
	assert_true(before.verified)
	assert_eq(flow.profile.prologue_done[-1], FIRST)
	assert_eq(flow.profile.prologue_end, "")
	assert_eq(flow.profile.prologue_scene(db.story), SECOND)
	assert_true(flow.strategic_evacuation() == null)
	var signed_path := StoryFlow.STRATEGIC_DIRECTORY % RUN
	var first_bytes := FileAccess.get_file_as_bytes(signed_path)
	assert_true(not first_bytes.is_empty())
	# An edited/stale in-memory predecessor cannot overwrite the current file.
	var id := DataConvert.to_int(before.roster[0]["id"])
	flow.profile.group_layout.set_group(1, PackedInt32Array([id]))
	assert_false(_deploy(flow, campaign, SECOND))
	assert_eq(FileAccess.get_file_as_bytes(signed_path), first_bytes)
	assert_eq(campaign.state.story_id, FIRST)

	# A cold reopen of the genuine first victory can make the next operation.
	flow = _flow(db)
	assert_eq(flow.profile.prologue_scene(db.story), SECOND)
	var saved := flow.profile.battle
	assert_true(_deploy(flow, campaign, SECOND), flow.notice)
	var second := campaign.state
	assert_eq(second.story_id, SECOND)
	assert_eq(second.day, 1)
	assert_eq(second.duration, 3)
	assert_eq(second.days_before, saved.days_before + saved.day)
	assert_eq(second.gold, saved.gold, "no new grant or challenge cut to carried gold")
	assert_eq(second.powder, saved.powder)
	assert_eq(second.mana, saved.mana)
	assert_eq(second.metal, saved.metal)
	assert_eq(second.buildings, saved.buildings)
	assert_eq(second.fort, saved.fort, "the same physical castle, not a repaired copy")
	assert_eq(second.roster.size(), saved.roster.size())
	assert_eq(second.next_id, saved.next_id)
	for index in second.roster.size():
		for key: String in ["id", "kind", "fit", "xp", "gear"]:
			assert_eq(second.roster[index][key], saved.roster[index][key])
		var old_wounded: Array = saved.roster[index]["wounded"]
		var new_wounded: Array = second.roster[index]["wounded"]
		assert_eq(new_wounded.size(), old_wounded.size())
	assert_true(second.verified and second.audit().is_empty())
	assert_true(flow.strategic_ending().is_empty())

	# Two real quiet dawn actions in the independent final operation, then
	# only the final day's explicit cargo choice admits its authored battle.
	for day in range(1, 3):
		assert_eq(campaign.state.day, day)
		assert_true(SceneCalendar.quiet(campaign.state))
		assert_false(flow.load_evacuation_cargo(campaign, 0, 0))
		assert_true(campaign._advance(null))
		flow.sync(campaign.state, true)
		var checkpoint := CampaignCodec.encode(campaign.state)
		flow = _flow(db)
		assert_true(_deploy(flow, campaign, SECOND))
		assert_eq(CampaignCodec.encode(campaign.state), checkpoint)
	assert_eq(campaign.state.day, 3)
	assert_false(SceneCalendar.quiet(campaign.state))
	assert_false(CampaignBattle.begin(campaign.state, false))
	var gold := campaign.state.gold
	var powder := campaign.state.powder
	assert_true(flow.load_evacuation_cargo(campaign, 1, 0))
	assert_eq(campaign.state.gold, gold - 1)
	assert_eq(campaign.state.powder, powder)
	assert_false(flow.load_evacuation_cargo(campaign, 1, 0))
	assert_true(CampaignBattle.begin(campaign.state, false))
	BattleSave.remove(StoryFlow.STRATEGIC_DIRECTORY % RUN)


func test_same_home_transition_rebases_local_deadlines_without_new_people_or_money() -> void:
	# Conversion-only fixture: the real native victory/commit is exercised by
	# the other test. Use explicit damaged/idle/wounded values here.
	var db := _db()
	var profile := StoryProfile.new()
	profile.strategic_prologue = true
	_decline_optional(profile, db)
	var before := profile.prepare(db, FIRST)
	if before == null:
		fail("first siege fixture unavailable")
		return
	assert_eq(before.build(db, "market"), "")
	before.day = 3
	before.phase = CampaignState.Phase.VICTORY
	before.scene_end = "held"
	before.earn("assault", 7500)
	before.idle_buildings["market"] = 4
	before.hungry = true
	before.castle_event_record.guard_used = true
	before.castle_event_record.cavalry_day = 2
	before.castle_event_record.gold_day = 3
	before.castle_event_record.breaches.append(0)
	var walls: Array = before.fort["walls"]
	walls[0] = maxi(1, DataConvert.to_int(walls[0]) - 20)
	var person: Dictionary = before.roster[0]
	person["fit"] = DataConvert.to_int(person["fit"]) - 1
	person["wounded"] = [5]
	person[Tiltyard.PROMOTED_DAY] = 3
	assert_true(before.audit().is_empty())
	assert_true(profile.record_victory(db))
	var predecessor := CampaignCodec.encode(before)
	var second := profile.prepare(db, SECOND)
	assert_true(second != null)
	if second == null:
		return
	assert_eq(CampaignCodec.encode(before), predecessor, "conversion never edits the predecessor")
	assert_eq(
		JSON.stringify(JSON.parse_string(JSON.stringify(second.fort))),
		JSON.stringify(JSON.parse_string(JSON.stringify(before.fort)))
	)
	assert_eq(second.gold, before.gold)
	assert_eq(second.powder, before.powder)
	assert_eq(second.roster.size(), before.roster.size())
	assert_eq(
		DataConvert.to_int(second.roster[0]["fit"]), DataConvert.to_int(before.roster[0]["fit"])
	)
	assert_eq(PackedInt32Array(second.roster[0]["wounded"] as Array), PackedInt32Array([2]))
	assert_false(second.roster[0].has(Tiltyard.PROMOTED_DAY))
	assert_eq(second.idle_buildings["market"], 1)
	assert_false(second.working("market"))
	assert_true(second.castle_event_record.guard_used)
	assert_eq(second.castle_event_record.cavalry_day, 0)
	assert_eq(second.castle_event_record.gold_day, 0)
	assert_eq(second.castle_event_record.breaches, PackedInt32Array([0]))
	assert_true(second.hungry)
	assert_true(second.verified and second.audit().is_empty())
	var copy := StoryCodec.decode(StoryCodec.encode(profile), db)
	assert_true(copy != null and copy.battle.story_id == SECOND)


func test_second_complete_native_army_can_reach_only_secret_ending() -> void:
	_exact_second(1, ScriptedBattle.Outcome.HELD)


func test_second_unpaid_future_army_is_defeat_not_secret_or_evacuation() -> void:
	_exact_second(20, ScriptedBattle.Outcome.LOST)


func test_second_actual_escape_is_route_even_before_full_army_arrives() -> void:
	_exact_second(20, ScriptedBattle.Outcome.AWAY)


func _exact_second(squads: int, outcome: ScriptedBattle.Outcome) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _db()
	const PRICE := 105
	db.get_unit(&"archer").cost_gold = PRICE
	db.get_unit(&"archer").squad_size = 4
	var evacuate := outcome == ScriptedBattle.Outcome.AWAY
	var terms: Dictionary = db.story.nodes[SECOND]["calendar"][0]
	terms["clock"] = 240 if evacuate else 60
	terms["exit_at"] = 2 if evacuate else 50
	terms["share"] = 25 if evacuate else 50
	terms["crowd"] = 200
	terms["exact_script"] = {"budget": PRICE * squads, "min_tier": 1, "max_tier": 3}
	terms["marches"] = [
		{"at": terms["clock"] - 1, "from": "east", "kind": "archer", "men": 4 * squads}
	]
	assert_true(ScriptedBattle.terms_valid(terms, db))
	var run := "%s_%d" % [RUN, outcome]
	var path := StoryFlow.STRATEGIC_DIRECTORY % run
	BattleSave.remove(path)
	var flow := _flow(db, run)
	var campaign := CampaignFlow.new()
	campaign.db = db
	for id: String in ["bruno_drill", "gang_hunt", "caravan"]:
		flow.request("decline", id)
		flow.process(campaign)
	assert_true(_deploy(flow, campaign, FIRST), flow.notice)
	if campaign.state == null:
		return
	for day in range(1, 4):
		if not _fight(flow, campaign, db):
			fail("fixture first native day %d did not hold" % day)
			return
		if day < 3:
			assert_true(campaign._advance(null))
			flow.sync(campaign.state, true)
	assert_true(_deploy(flow, campaign, SECOND), flow.notice)
	for day in range(1, 3):
		assert_true(campaign._advance(null))
		flow.sync(campaign.state, true)
	assert_true(flow.load_evacuation_cargo(campaign, 0, 0))
	var retry := CampaignCodec.encode(campaign.state)
	var signed_morning := FileAccess.get_file_as_bytes(path)
	assert_true(campaign._advance(null))
	var state := campaign.state
	var replay := CampaignBattle.scenario(state, db)
	var fallback := BattleSetup.from_replay(db, replay)
	fallback.siege.winner = 0
	fallback.siege.phase = SiegeBattle.Phase.FINISHED
	var active_bytes := CampaignCodec.encode(state)
	assert_false(
		CampaignBattle.settle(state, fallback), "a phantom fallback result is not a paid army"
	)
	assert_eq(CampaignCodec.encode(state), active_bytes)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	_generation += 1
	assert_true(runner.begin_defense(state, _generation), SiegeRefusal.text())
	if runner.live == null:
		return
	for i in range(terms["clock"] * SimWorld.TICK_RATE / 20 + 10):
		if runner.live.winner != SimWorld.NO_WINNER or not runner.live.stopped.is_empty():
			break
		if evacuate and world.siege.scripted.open and i % 2 == 0:
			_retreat_all(runner)
		runner.start(20)
		runner.collect()
	var task := world.siege.scripted
	assert_eq(runner.live.stopped, "")
	assert_eq(task.outcome, outcome)
	assert_eq(runner.live.winner, 1 if outcome == ScriptedBattle.Outcome.LOST else 0)
	if evacuate:
		_check_escape_threshold(state, runner)
	assert_true(campaign.process(world, null, runner.live))
	flow.sync(campaign.state, true)
	assert_true(state.verified and state.audit().is_empty())
	var reopened := _flow(db, run)
	if outcome == ScriptedBattle.Outcome.LOST:
		assert_true(task.plan_paid < task.gold)
		assert_eq(state.phase, CampaignState.Phase.DEFEAT)
		assert_eq(
			state.summary, "The full army had not arrived before the siege ended. Retry the battle."
		)
		assert_eq(flow.strategic_ending(), "")
		assert_eq(reopened.profile.prologue_done[-1], FIRST)
		assert_eq(reopened.strategic_ending(), "")
		assert_eq(FileAccess.get_file_as_bytes(path), signed_morning)
		assert_eq(CampaignCodec.encode(reopened.profile.battle), retry)
		assert_true(flow.strategic_evacuation() == null)
	elif outcome == ScriptedBattle.Outcome.HELD:
		assert_eq(task.plan_paid, task.gold)
		assert_eq(state.phase, CampaignState.Phase.VICTORY)
		assert_eq(reopened.strategic_ending(), "held")
		assert_true(reopened.strategic_evacuation() == null)
	else:
		assert_true(task.plan_paid < task.gold)
		assert_eq(state.phase, CampaignState.Phase.VICTORY)
		assert_eq(reopened.strategic_ending(), "evacuated")
		var exported := reopened.strategic_evacuation()
		assert_true(exported != null)
		if exported != null:
			assert_eq(exported.mission_id, SECOND)
			assert_eq(exported.source_day, 3)
			assert_eq(exported.people, task.away)
			var chapter := StrategicChapter.load_default(db)
			assert_true(chapter.open(run, "road", null, exported) != null)
	assert_false(_deploy(reopened, campaign, db.story.start), "no ordinary act bypass")
	BattleSave.remove(path)


func _retreat_all(runner: SimRunner) -> void:
	var world := runner.world
	var fort := world.siege.fortress
	for gate in fort.all_gates:
		if (
			fort.center(gate).x < world.siege.keep.point.x
			and gate.gate
			and gate.hp > 0
			and not gate.leaves_open
		):
			runner.queue_command(
				SiegeCommand.create(world.tick + 1, SiegeCommand.Action.OPEN_GATE, gate.index)
			)
	var ids := PackedInt32Array()
	for squad in world.squads:
		if squad.team == 0 and squad.is_alive() and not squad.routed:
			ids.append(squad.id)
	if not ids.is_empty():
		runner.queue_command(
			MoveCommand.create(world.tick + 1, ids, world.siege.scripted.exit_point)
		)


func _check_escape_threshold(state: CampaignState, runner: SimRunner) -> void:
	var world := runner.world
	var raw: Dictionary = runner.live.owner._native.call(&"receipt", _generation, world.tick)
	var native := runner.live.owner.snapshot()
	native[1] = 1
	var proof := StoryOperationPrologue.Proof._digest(native, true)
	assert_true(StoryOperationEvacuated._terminal(state, world, raw, proof))
	var report: PackedInt64Array = raw["script"]
	assert_true(report[1] * 100 >= report[2] * report[3])
	# The same actual terminal receipt with an impossible AWAY count or an
	# altered threshold must fail before any manifest could be extracted.
	var malformed := raw.duplicate(true)
	var low := report.duplicate()
	low[1] = 1
	assert_true(low[1] * 100 < low[2] * low[3])
	malformed["script"] = low
	assert_false(StoryOperationEvacuated._terminal(state, world, malformed, proof))
	var wrong_share := report.duplicate()
	wrong_share[3] -= 1
	malformed["script"] = wrong_share
	assert_false(StoryOperationEvacuated._terminal(state, world, malformed, proof))
