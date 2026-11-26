extends TestCase

const PHASE := CampaignState.Phase

const STORY_CHALLENGE: int = -1

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_validates_graph_links_and_reward_references() -> void:
	assert_empty(db.story.errors)
	assert_eq(db.story.order.size(), 42)
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(StoryCatalog.PATH))
	var entries: Array = raw["entries"]
	var first: Dictionary = entries[0]
	first["next"] = ["bogus", db.story.start]
	first["relic"] = "missing_reward"
	var broken := StoryCatalog.parse(JSON.stringify(raw), db)
	assert_true("invalid content" in " ".join(broken.errors))
	assert_true("invalid forward route" in " ".join(broken.errors))


func test_bot_reaches_end_of_five_acts_with_persistent_upgrades() -> void:
	var profile := StoryProfile.new()
	profile.name = "story_test"
	var initial_veteran_id := 1
	while not profile.unlocked(db.story).is_empty():
		var id := profile.unlocked(db.story)[0]
		var state := profile.prepare(db, id)
		if state == null:
			fail("unavailable stage " + id)
			return
		if not _finish(state):
			return
		assert_true(profile.record_victory(db), id)
		var options := profile.research_options(db.story)
		if not options.is_empty():
			var a: Dictionary = options[0]
			var b: Dictionary = options[1]
			assert_true(profile.research(db.story, str(a["id"])))
			assert_false(profile.research(db.story, str(b["id"])))
		if profile.completed.size() >= 4 and profile.specialty.is_empty():
			assert_true(profile.specialize(db.story, "artillery"))
		if not profile.relics.is_empty():
			assert_true(profile.equip(profile.relics[0]))
		var encoded := StoryCodec.encode(profile)
		var loaded := StoryCodec.decode(encoded, db)
		if loaded == null:
			fail("invalid checkpoint after " + id)
			return
		assert_eq(StoryCodec.encode(loaded), encoded)
		assert_true(loaded.battle.next_id > initial_veteran_id)
		profile = loaded
	assert_eq(profile.completed[-1], db.story.finale)
	assert_true(profile.completed.size() >= 12)
	assert_true(profile.choices.size() == db.story.research.size())
	assert_true(profile.specialty == "artillery")


func test_all_forty_two_battle_definitions_are_playable() -> void:
	for id in db.story.order:
		var row := db.story.nodes[id]
		var state := CampaignState.start(
			db,
			DataConvert.to_int(row["seed"]),
			DataConvert.to_int(row["difficulty"]),
			DataConvert.to_int(row["oaths"])
		)
		state.story_id = id
		state.duration = DataConvert.to_int(row["days"])
		assert_true(_finish(state), id)


func test_a_fallen_named_squad_stays_out_of_the_next_encounter() -> void:
	var profile := StoryProfile.new()
	var state := profile.prepare(db, db.story.start)
	var victim: Dictionary = state.roster.pop_back()
	var lost_id := DataConvert.to_int(victim["id"])
	state.phase = PHASE.VICTORY
	state.day = state.duration
	assert_true(profile.record_victory(db))
	var next := profile.prepare(db, profile.unlocked(db.story)[0])
	for entry in next.roster:
		assert_false(DataConvert.to_int(entry["id"]) == lost_id)
	assert_true(next.next_id >= state.next_id)


## Plays [param state] to the end with the scripted garrison. Content checks run at the Story
## challenge: the bot has no micro, so it is only expected to beat the gentlest setting
## (Standard and Hard are measured by tools/difficulty_survey.gd, see docs/BALANCE.md).
func _finish(state: CampaignState) -> bool:
	state.challenge = STORY_CHALLENGE
	while state.phase != PHASE.VICTORY:
		_prepare(state)
		if not CampaignBattle.begin(state, false) or not _resolve(state):
			return false
		if CampaignBattle.raid_due(state):
			if not CampaignBattle.begin(state, true) or not _resolve(state):
				return false
		state.ransom()
		if not state.advance():
			fail("cannot advance " + state.story_id)
			return false
	return true


func _prepare(state: CampaignState) -> void:
	if not state.buildings.has("smithy"):
		state.build(db, "smithy")
	for section: int in [2, 1, 3, 0, 4]:
		for i in 3:
			CampaignFort.change(state, db, SiegeCommand.Action.REPAIR, section, &"")
	var node := db.story.nodes[state.story_id]
	if node.get("objective") == "gates":
		CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, 1, &"cannon")
	CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, 2, &"cannon")
	CampaignFort.change(state, db, SiegeCommand.Action.UPGRADE_POWER, 2, &"")
	while state.fit_count() < 22 and state.hire(db, &"archer").is_empty():
		pass
	state.stock("powder")


func _resolve(state: CampaignState) -> bool:
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	if world.front != null and world.front.objective == "sortie":
		_order_sortie(world)
	while world.get_winner() == SimWorld.NO_WINNER and world.tick < world.siege.assault_end:
		world.step()
		if world.front != null and world.front.objective in ["boss", "gates"]:
			if world.tick % (5 * SimWorld.TICK_RATE) == 1:
				_focus_threat(world)
	if world.get_winner() != 0:
		fail(
			(
				"%s day %d phase %d lost to AI after %d ticks"
				% [state.story_id, state.day, state.phase, world.tick]
			)
		)
		return false
	assert_empty(world.validate())
	return CampaignBattle.settle(state, world)


static func _order_sortie(world: SimWorld) -> void:
	var ids := PackedInt32Array()
	for squad in world.squads:
		if squad.team == 0 and not squad.def.is_ranged():
			ids.append(squad.id)
	world.queue_command(
		SiegeCommand.create(1, SiegeCommand.Action.ATTACK_ENGINE, world.front.camp_id, ids)
	)


static func _focus_threat(world: SimWorld) -> void:
	var threat: SiegeMachine
	for machine in world.siege.machines:
		if machine.active() and (threat == null or machine.id == world.front.boss_engine):
			threat = machine
	if threat == null:
		return
	var ids := PackedInt32Array()
	for squad in world.squads:
		if (
			squad.team == 0
			and squad.def.is_ranged()
			and squad.wall_section == threat.target_section
		):
			ids.append(squad.id)
	if not ids.is_empty():
		world.queue_command(
			SiegeCommand.create(world.tick + 1, SiegeCommand.Action.ATTACK_ENGINE, threat.id, ids)
		)
