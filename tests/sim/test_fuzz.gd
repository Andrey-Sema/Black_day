extends TestCase
## Tries to break the game with corrupted input: mutated saves (re-signed, as a forger who
## extracted the signing key would do), mutated story profiles, broken rules and unit tables,
## and a storm of random commands into a live siege. Nothing may crash (the runner fails on
## any script error), and whatever a decoder accepts must satisfy the game's invariants.
## Seeded, so every failure reproduces.

const ROUNDS: int = 250
const STORM_TICKS: int = 40 * SimWorld.TICK_RATE
const JUNK: Array = [null, -1, 0, 1, 7, 99999999, -99999999, 2.5, "", "x", "1", [], {}, true]

var db: GameDB
var rng := RandomNumberGenerator.new()


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	rng.seed = 4242


func test_mutated_campaign_saves_are_rejected_or_sane() -> void:
	var base := _campaign_save()
	var accepted := 0
	for round_index in ROUNDS:
		var root: Dictionary = JSON.parse_string(base)
		var state_data: Dictionary = root["state"]
		for i in rng.randi_range(1, 3):
			_mutate(state_data)
		root["signature"] = Seal.signature_of(JSON.stringify(state_data))
		var loaded := CampaignCodec.decode(JSON.stringify(root), db)
		if loaded == null:
			continue
		accepted += 1
		_assert_sane(loaded, "round %d" % round_index)
		if accepted <= 12:
			_play_briefly(loaded)
	assert_true(accepted > 0, "some harmless mutations must still load")


func test_garbage_text_never_loads() -> void:
	var base := _campaign_save()
	for text: String in ["", "{", "[]", "null", "1", base.substr(0, base.length() / 2), "\u0000"]:
		assert_eq(CampaignCodec.decode(text, db), null, "loaded: %s" % text.left(20))
	var root: Dictionary = JSON.parse_string(base)
	(root["state"] as Dictionary)["gold"] = 1200
	assert_eq(CampaignCodec.decode(JSON.stringify(root), db), null, "stale signature")


func test_mutated_story_profiles_are_rejected_or_sane() -> void:
	var profile := StoryProfile.new()
	profile.name = "fuzz"
	profile.prepare(db, db.story.start)
	var base := StoryCodec.encode(profile)
	for round_index in ROUNDS:
		var root: Dictionary = JSON.parse_string(base)
		var data: Dictionary = root["profile"]
		_mutate(data)
		root["signature"] = Seal.signature_of(JSON.stringify(data))
		var loaded := StoryCodec.decode(JSON.stringify(root), db)
		if loaded == null:
			continue
		assert_true(StoryCatalog.valid_id(loaded.name), "round %d name" % round_index)
		for id in loaded.completed:
			assert_true(db.story.nodes.has(id), "round %d unknown scene %s" % [round_index, id])
		if loaded.battle != null:
			_assert_sane(loaded.battle, "round %d battle" % round_index)


func test_mutated_rules_report_errors_instead_of_crashing() -> void:
	var text := FileAccess.get_file_as_string(RulesCatalog.PATH)
	for round_index in ROUNDS:
		var data: Dictionary = JSON.parse_string(text)
		for i in rng.randi_range(1, 4):
			_mutate(data)
		var rules := RulesCatalog.parse(JSON.stringify(data), SimWorld.TICK_RATE)
		if rules.errors.is_empty():
			assert_true(rules.morale.check_ticks >= 1, "round %d" % round_index)
			assert_eq(rules.director.challenge_waves.size(), 3, "round %d" % round_index)


func test_mutated_unit_rows_report_errors_instead_of_crashing() -> void:
	var lines := FileAccess.get_file_as_string(GameDB.UNITS_PATH).split("\n")
	for round_index in ROUNDS:
		var broken := lines.duplicate()
		var row := rng.randi_range(9, broken.size() - 2)
		var cells := broken[row].split(",")
		cells[rng.randi_range(0, cells.size() - 1)] = str(_junk())
		broken[row] = ",".join(cells)
		var result := DataLoader.parse_units_csv("\n".join(broken), "fuzz", SimWorld.TICK_RATE)
		for def: UnitDef in result.defs.values():
			assert_true(
				def.max_hp > 0 and def.squad_size > 0, "round %d %s" % [round_index, def.id]
			)
			assert_true(def.attack_interval_ticks >= 1, "round %d %s" % [round_index, def.id])


func test_command_storm_keeps_the_siege_consistent() -> void:
	var state := CampaignState.start(db, 77, 1, 0)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var accepted := 0
	for tick in STORM_TICKS:
		if tick % 4 == 0:
			var command := SimCommand.from_dict(_random_command(world))
			if command != null and world.queue_command(command):
				accepted += 1
		world.step()
		if tick % 100 == 0:
			assert_empty(world.validate(), "tick %d" % tick)
		if world.get_winner() != SimWorld.NO_WINNER:
			break
	assert_empty(world.validate(), "end")
	assert_true(accepted > 0, "the storm must reach the simulation")


func _campaign_save() -> String:
	var state := CampaignState.start(db, 31, 1, 0)
	state.build(db, "market")
	state.hire(db, &"archer")
	return CampaignCodec.encode(state)


## Replaces, removes or adds one value somewhere inside [param container].
func _mutate(container: Variant) -> void:
	var node: Variant = container
	for depth in rng.randi_range(0, 3):
		var child: Variant = _pick_child(node)
		if not (child is Dictionary or child is Array):
			break
		node = child
	var junk: Variant = _junk()
	if node is Dictionary:
		var dict: Dictionary = node
		if dict.is_empty() or rng.randf() < 0.1:
			dict["junk_%d" % rng.randi()] = junk
			return
		var key: Variant = dict.keys()[rng.randi_range(0, dict.size() - 1)]
		if rng.randf() < 0.2:
			dict.erase(key)
		else:
			dict[key] = junk
	elif node is Array:
		var list: Array = node
		if list.is_empty() or rng.randf() < 0.2:
			list.append(junk)
		else:
			list[rng.randi_range(0, list.size() - 1)] = junk


## A fresh junk value (constant arrays and dictionaries are read-only).
func _junk() -> Variant:
	var value: Variant = JUNK[rng.randi_range(0, JUNK.size() - 1)]
	if value is Array or value is Dictionary:
		return str_to_var(var_to_str(value))
	return value


func _pick_child(node: Variant) -> Variant:
	if node is Dictionary and not (node as Dictionary).is_empty():
		var dict: Dictionary = node
		return dict[dict.keys()[rng.randi_range(0, dict.size() - 1)]]
	if node is Array and not (node as Array).is_empty():
		var list: Array = node
		return list[rng.randi_range(0, list.size() - 1)]
	return null


func _assert_sane(state: CampaignState, label: String) -> void:
	var economy := state.economy
	assert_true(state.gold >= 0 and state.gold <= economy.gold_limit, label + " gold")
	assert_true(state.powder >= 0 and state.powder <= state.powder_cap(), label + " powder")
	assert_true(state.mana >= 0 and state.mana <= state.mana_cap(), label + " mana")
	assert_true(state.day >= 1 and state.day <= state.duration, label + " day")
	assert_true(state.roster.size() <= state.squad_cap(), label + " roster size")
	for row in state.roster:
		var kind := StringName(str(row.get("kind")))
		assert_true(db.has_unit(kind), label + " unit " + kind)
		var fit := DataConvert.to_int(row.get("fit"))
		assert_true(fit >= 0 and fit <= db.get_unit(kind).squad_size, label + " fit")


func _play_briefly(state: CampaignState) -> void:
	if not state.can_manage():
		return
	if state.phase == CampaignState.Phase.NIGHT and not state.advance():
		return
	if not CampaignBattle.begin(state, false):
		return
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	for i in 60:
		world.step()
	assert_empty(world.validate())


func _random_command(world: SimWorld) -> Dictionary:
	var kinds := [
		"move",
		"form_line",
		"attack",
		"attack_move",
		"retreat",
		"sortie",
		"set_formation",
		"set_stance",
		"set_fire_mode",
		"hero",
		"siege",
		"nonsense"
	]
	var ids: Array = []
	for i in rng.randi_range(0, 3):
		if rng.randf() < 0.8 and not world.squads.is_empty():
			ids.append(world.squads[rng.randi_range(0, world.squads.size() - 1)].id)
		else:
			ids.append(_junk())
	var point := {"x": rng.randf_range(-500, 4000), "y": rng.randf_range(-500, 1200)}
	var data := {
		"type": kinds[rng.randi_range(0, kinds.size() - 1)],
		"tick": world.tick + rng.randi_range(-5, 5),
		"squad_ids": ids,
		"squad_id": ids[0] if not ids.is_empty() else 0,
		"target_id": rng.randi_range(-2, 80),
		"target": rng.randi_range(-2, 12),
		"operation": rng.randi_range(-2, 40),
		"profile": ["arrow", "cannon", "stakes", "mine", "", "nope"][rng.randi_range(0, 5)],
		"point": point,
		"start": point,
		"end": {"x": rng.randf_range(-500, 4000), "y": rng.randf_range(-500, 1200)},
		"facing": {"x": rng.randf_range(-1, 1), "y": rng.randf_range(-1, 1)},
		"formation": rng.randi_range(-2, 9),
		"stance": rng.randi_range(-2, 6),
		"mode": rng.randi_range(-2, 6),
		"queued": rng.randf() < 0.5,
	}
	if rng.randf() < 0.15:
		_mutate(data)
	return data


func test_mutated_replay_setups_never_crash() -> void:
	var state := CampaignState.start(db, 77, 1, 0)
	assert_true(CampaignBattle.begin(state, false))
	var base := JSON.stringify(CampaignBattle.scenario(state, db).to_dict())
	for round_index in 120:
		var data: Dictionary = JSON.parse_string(base)
		for i in rng.randi_range(1, 4):
			_mutate(data)
		var setup: Variant = data.get("setup")
		if not setup is Dictionary:
			continue
		var replay := Replay.new()
		replay.setup = setup
		replay.rng_seed = DataConvert.to_int(data.get("seed"))
		var world := BattleSetup.from_replay(db, replay)
		for tick in 30:
			world.step()
		assert_empty(world.validate(), "round %d" % round_index)
