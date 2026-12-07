extends SceneTree
## Campaign-defense stress harness; no game rule files modified.
## -- --plan=mixed --seed=23 --gold=15000 --map=raven_keep --pressure=stock

const A := SiegeCommand.Action
const PURSE := 6000
const RESERVE := 330
var db: GameDB
var purse_override := PURSE
var trace_invalid := false
var checkpoints := PackedInt32Array()
var checkpoint_failures := 0


func _initialize() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	var plan := "mixed"
	var scene := "raven_keep"
	var pressure := "stock"
	var seed := 23
	var gold := 0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--plan="):
			plan = arg.trim_prefix("--plan=")
		elif arg.begins_with("--map="):
			scene = arg.trim_prefix("--map=")
		elif arg.begins_with("--seed="):
			seed = arg.trim_prefix("--seed=").to_int()
		elif arg.begins_with("--gold="):
			gold = arg.trim_prefix("--gold=").to_int()
		elif arg.begins_with("--purse="):
			purse_override = arg.trim_prefix("--purse=").to_int()
		elif arg == "--trace-invalid":
			trace_invalid = true
		elif arg == "--script-only":
			NativeBridge.enabled = false
		elif arg.begins_with("--checkpoints="):
			for item in arg.trim_prefix("--checkpoints=").split(",", false):
				checkpoints.append(item.to_int())
		elif arg.begins_with("--pressure="):
			pressure = arg.trim_prefix("--pressure=")
	if plan not in ["mixed", "artillery", "double", "reserve", "double_v2", "artillery_v2"]:
		quit(2)
		return
	quit(_run(plan, scene, pressure, seed, gold))


func _run(plan: String, scene: String, pressure: String, seed: int, gold: int) -> int:
	var profile := StoryProfile.new()
	if scene != db.story.start:
		for id: String in db.story.order:
			if scene in db.story.next_after(id):
				profile.completed.append(id)
				break
	var state := profile.prepare(db, scene)
	if state == null or state.story_assault:
		push_error("Missing defensive mission: " + scene)
		return 1
	if purse_override > 0:
		state.open_balance("start", purse_override)
	var purse := state.gold
	state.seed_value = seed
	state.challenge = 0
	_prepare(state, plan)
	if not CampaignBattle.begin(state, false):
		push_error("Battle did not start")
		return 1
	var replay := CampaignBattle.scenario(state, db)
	var settings: Dictionary = replay.setup["campaign"]
	if gold > 0:
		var combined := mini(gold, DataConvert.to_int(settings["story_budget_limit"]))
		var west := combined * db.rules.director.west_front_share_percent / 100
		settings["west_budget"] = west
		settings["story_budget"] = combined - west
	if pressure == "deploy":
		# Isolated diagnostic: allow larger and more frequent waves, retaining a paid cap.
		settings["extra_squads"] = CampaignBattle.MAX_EXTRA_SQUADS
		settings["waves"] = CampaignBattle.MAX_WAVES
	var world := BattleSetup.from_replay(db, replay)
	var siege := world.siege
	var director := world.commander
	if pressure in ["slots", "deploy"]:
		# The opening clamps the setting after replay load; isolate the clamp for this test.
		director.extra_squads = CampaignBattle.MAX_EXTRA_SQUADS
	var fort := siege.fortress
	var begin_hp := siege.keep.hp
	var begin_troops := world.alive_count(0)
	var begin_walls := siege.works.walls.size()
	var begin_towers := siege.towers.size() + siege.works.towers.size()
	var east := director.budget
	var west := director.west_budget
	var first_hit := -1
	var first_breach := -1
	var first_outer := -1
	var peak := 0
	var placed_enemies := 0
	var east_waves := PackedInt32Array()
	var east_spend := PackedInt32Array()
	var west_spend := PackedInt32Array()
	var courtyard: Dictionary[int, bool] = {}
	var idle := 0
	var near := 0
	var reasons: Array[String] = []
	var edge := fort.courtyard_bounds().grow(-24.0)
	var deadline := siege.assault_end
	var overlap_found := false
	while world.get_winner() == SimWorld.NO_WINNER and world.tick < deadline + 2:
		var waves := director.waves
		var before: Array = _wall_probe(world) if trace_invalid and not overlap_found else []
		world.step()
		if trace_invalid and not overlap_found:
			var after := _wall_probe(world)
			var seen: Dictionary[Vector2, bool] = {}
			for pair: Array in after:
				var position: Vector2 = pair[3]
				if position.is_finite() and seen.has(position):
					print("WALL_FIRST_DUPLICATE ", world.tick, " before=", before, " after=", after)
					overlap_found = true
					break
				seen[position] = true
		peak = maxi(peak, world.alive_count(1))
		if waves != director.waves:
			east_waves.append(director.main_section + 1)
			east_spend.append(director.spent)
			west_spend.append(director.west_spent)
		if first_hit < 0 and siege.keep.hp < begin_hp:
			first_hit = world.tick
		if first_outer < 0 and siege.works.walls.size() < begin_walls:
			first_outer = world.tick
		if world.tick % SimWorld.TICK_RATE == 2:
			var previous_orders := world._pending.size()
			StoryBot.use_heroes(world)
			VeteranCampaignBot.intercept(world, false)
			VeteranCampaignBot.engines(world)
			if not checkpoints.is_empty():
				for index in range(previous_orders, world._pending.size()):
					replay.record(world._pending[index])
		if checkpoints.has(world.tick):
			_verify_checkpoint(world, replay)
		if world.tick % 10 == 0:
			var down := _broken(fort)
			if first_breach < 0 and down.x + down.y > 0:
				first_breach = world.tick
			for unit in world.units:
				if unit.team == 1 and edge.has_point(unit.pos) and unit.is_alive():
					courtyard[unit.id] = true
			for squad in world.squads:
				if squad.team == 1 and not squad.routed and squad.is_alive():
					var member := squad.members[0]
					if (
						absf(squad.anchor.x - fort.x) < 340.0
						or absf(squad.anchor.x - fort.ring.rear_x) < 340.0
					):
						near += 1
						idle += int(
							(
								member.still_ticks >= 5 * SimWorld.TICK_RATE
								and member.state == SimUnit.State.IDLE
							)
						)
		if world.tick % (20 * SimWorld.TICK_RATE) == 0:
			var problems := world.validate()
			reasons.append_array(problems)
			if trace_invalid:
				for problem in problems:
					if not problem.begins_with("invalid rampart position for unit "):
						continue
					var id := problem.trim_prefix("invalid rampart position for unit ").to_int()
					var unit := world.get_unit(id)
					var squad := world.get_squad(unit.squad_id)
					print(
						"WALL_INVARIANT ",
						[
							world.tick,
							id,
							unit.team,
							unit.def.id,
							squad.wall_section,
							unit.pos,
							unit.rampart_slot,
							unit.pos.distance_to(unit.rampart_slot)
						]
					)
	placed_enemies = world._next_unit_id - 1 - begin_troops
	var down := _broken(fort)
	print(
		"SIEGE ",
		(
			JSON
			. stringify(
				{
					"plan": plan,
					"map": scene,
					"seed": seed,
					"case_budget": gold,
					"pressure": pressure,
					"t": world.tick,
					"deadline": deadline,
					"winner": world.get_winner(),
					"gold_player": purse,
					"player_spent": purse - state.gold,
					"player_start": begin_troops,
					"player_end": world.alive_count(0),
					"tower_start": begin_towers,
					"outer_start": begin_walls,
					"outer_end": siege.works.walls.size(),
					"tower_wall_end": siege.towers.size(),
					"keep_hp": siege.keep.hp,
					"keep_start": begin_hp,
					"keep_destroyed": siege.keep.destroyed,
					"keep_first": first_hit,
					"breach_first": first_breach,
					"outer_first": first_outer,
					"east_down": down.x,
					"west_down": down.y,
					"enemy_east": east,
					"enemy_west": west,
					"spent_east": director.spent,
					"spent_west": director.west_spent,
					"east_spend_wave": east_spend,
					"west_spend_wave": west_spend,
					"east_lane": east_waves,
					"waves": director.waves,
					"peak_enemy": peak,
					"enemy_spawned_est": placed_enemies,
					"enemy_end": world.alive_count(1),
					"yard_seen": courtyard.size(),
					"powder_spent": world.supplies.powder_spent,
					"idle": idle,
					"front_samples": near,
					"checksum": world.checksum(),
					"invalid": reasons,
				}
			)
		)
	)
	return int(not reasons.is_empty() or checkpoint_failures > 0)


func _verify_checkpoint(world: SimWorld, replay: Replay) -> void:
	const PATH := "user://siege_lab_checkpoint.json"
	var written := BattleSave.write(world, replay, 1, "", "", PATH)
	var same := false
	var errors := PackedStringArray()
	if written == OK:
		var saved := BattleSave.read(PATH)
		if saved != null:
			var restored := BattleSetup.from_replay(db, saved.replay)
			same = saved.fast_forward(restored)
			errors = restored.validate()
	BattleSave.remove(PATH)
	checkpoint_failures += int(not same)
	print(
		"CHECKPOINT ",
		(
			JSON
			. stringify(
				{
					"tick": world.tick,
					"native": world.native != null,
					"equal": same,
					"checksum": world.checksum(),
					"invalid_after_reload": errors,
				}
			)
		)
	)


func _prepare(state: CampaignState, plan: String) -> void:
	state.build(db, "market")
	StoryBot.staff_smithy(db, state, RESERVE)
	if plan.ends_with("_v2"):
		state.build(db, "castle")
	var fort := StoryBot._fortress(db, state)
	var west := StoryBot.west_gate_flanks(fort)
	var gate := fort.gate_index
	if plan.begins_with("double"):
		PlaytestDoubleWall.buy(db, state)
		_towers(state, [gate - 2, gate + 2], [&"ballista", &"catapult"], true)
		if plan == "double_v2":
			_towers(state, west, [&"ballista", &"catapult", &"crossbow", &"crossbow"], true)
			_hire(state, [&"pikeman", &"swordsman", &"archer"], 12)
		else:
			_towers(state, west, [&"crossbow", &"arrow"], false)
			_hire(state, [&"archer", &"crossbowman"], 10)
	elif plan.begins_with("artillery"):
		_towers(
			state,
			[gate - 4, gate - 2, gate + 2, gate + 4],
			[&"ballista", &"catapult", &"mortar", &"cannon"],
			true
		)
		if plan == "artillery_v2":
			_towers(state, west, [&"ballista", &"catapult", &"cannon", &"crossbow"], true)
			_hire(state, [&"pikeman", &"archer"], 10)
		else:
			_towers(state, west, [&"ballista", &"crossbow"], true)
			_hire(state, [&"archer", &"crossbowman"], 10)
		for i in 4:
			state.stock("powder")
	elif plan == "reserve":
		_towers(state, [gate - 2, gate + 2], [&"crossbow", &"arrow"], false)
		_towers(state, west, [&"crossbow", &"arrow"], false)
		_hire(state, [&"pikeman", &"swordsman", &"gendarme", &"archer"], 19)
	else:
		_towers(
			state,
			[gate - 4, gate - 2, gate + 2, gate + 4],
			[&"crossbow", &"arrow", &"ballista", &"crossbow"],
			false
		)
		_towers(state, west, [&"crossbow", &"arrow", &"crossbow"], false)
		_hire(state, [&"archer", &"pikeman", &"swordsman", &"crossbowman"], 16)
	if not plan.ends_with("_v2") and state.gold > 700:
		state.build(db, "castle")
	StoryBot.post_unassigned_shooters(db, state)


func _towers(
	state: CampaignState, sites: Array[int], types: Array[StringName], upgrade: bool
) -> void:
	for i in mini(sites.size(), types.size()):
		var site := sites[i]
		if StoryBot.buy_tower(db, state, site, types[i], RESERVE).is_empty() and upgrade:
			if state.gold >= RESERVE + CampaignFort.cost_of(state.economy, A.UPGRADE_POWER):
				CampaignFort.change(state, db, A.UPGRADE_POWER, site, &"")


func _hire(state: CampaignState, kinds: Array[StringName], count: int) -> void:
	for i in count:
		if state.roster.size() >= state.squad_cap() and state.gold > 700:
			state.build(db, "barracks")
		var kind := kinds[i % kinds.size()]
		if state.gold - state.hire_price(db.get_unit(kind)) < RESERVE:
			continue
		state.hire(db, kind)


static func _broken(fort: SiegeFortress) -> Vector2i:
	var down := Vector2i.ZERO
	for segment in fort.segments:
		down.x += int(segment.hp <= 0)
	for segment in fort.ring.rear_sections():
		down.y += int(segment.hp <= 0)
	return down


static func _wall_probe(world: SimWorld) -> Array:
	var data: Array = []
	for idx in range(39, 47):
		var unit := world.get_unit(idx)
		if unit == null:
			continue
		var squad := world.get_squad(unit.squad_id)
		data.append(
			[
				idx,
				squad.id,
				squad.wall_section,
				unit.rampart_slot,
				squad.wall_walk_path.duplicate(),
				unit.z,
				unit.pos
			]
		)
	return data
