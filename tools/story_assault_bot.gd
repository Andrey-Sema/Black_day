extends SceneTree
## Reproducible lower-route smoke/balance pilot, not a prediction of human win rates.
## godot --headless -s res://tools/story_assault_bot.gd -- --missions=ridge_pass --seed=71
## Compares an immediate attack to an engine-first attack with the same reinforcement policy.
## --policy=idle checks an army given no orders. --seconds=20 bounds smoke runs.
## --exposed posts the army at the rear and prebuilds camp at the front to test sorties.
## --campaign carries the front through each real deadline with a save/load every dawn.
## --plan=N overrides only the opening (0..13). Later choices use the previous day's losses.
## Omit --seconds for whole encounters; --verify rebuilds the world from the serialized replay.

const HIRE_ORDER: Array[StringName] = [
	&"swordsman", &"archer", &"pikeman", &"arquebusier", &"rondashier", &"gendarme"
]
const PROFILES: PackedStringArray = ["rush", "staged"]
const HIRE_INTERVAL: int = 2 * SimWorld.TICK_RATE
const STAGING_LIMIT: int = 36 * SimWorld.TICK_RATE
const ADVANCE_INTERVAL: int = 5 * SimWorld.TICK_RATE

var _campaign := false
var _plan := -1
var _seed := 71
var _repeats := 1
var _challenge := 0
var _seconds := 0
var _verify := false
var _camp := false
var _prebuild := false
var _exposed := false
var _legacy := false


func _initialize() -> void:
	var missions := PackedStringArray(["ridge_pass"])
	var policies := PROFILES
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--missions="):
			missions = arg.trim_prefix("--missions=").split(",", false)
		elif arg.begins_with("--plan="):
			_plan = clampi(arg.trim_prefix("--plan=").to_int(), 0, ExpeditionDirector.COUNT - 1)
		elif arg.begins_with("--policy="):
			policies = arg.trim_prefix("--policy=").split(",", false)
		elif arg.begins_with("--seed="):
			_seed = clampi(arg.trim_prefix("--seed=").to_int(), 0, CampaignState.MAX_SEED - 1000)
		elif arg.begins_with("--repeats="):
			_repeats = clampi(arg.trim_prefix("--repeats=").to_int(), 1, 100)
		elif arg.begins_with("--seconds="):
			_seconds = clampi(arg.trim_prefix("--seconds=").to_int(), 1, 720)
		elif arg.begins_with("--challenge="):
			_challenge = clampi(arg.trim_prefix("--challenge=").to_int(), -1, 1)
		elif arg == "--campaign":
			_campaign = true
		elif arg == "--verify":
			_verify = true
		elif arg == "--camp":
			_camp = true
		elif arg == "--exposed":
			_prebuild = true
			_exposed = true
		elif arg == "--prebuild":
			_prebuild = true
		elif arg == "--legacy-expedition":
			_legacy = true
	if _campaign and (_legacy or _seconds > 0):
		printerr("--campaign needs a current replay and complete days.")
		quit(1)
		return
	if _prebuild and (_legacy or _camp):
		printerr("Choose only one of --camp, --prebuild and --legacy-expedition.")
		quit(1)
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	if db.story == null or not db.story.errors.is_empty():
		printerr("The story catalog could not be loaded.")
		quit(1)
		return
	var failed := false
	var runs := 0
	for mission in missions:
		if not db.story.nodes.has(mission) or not db.story.is_assault(mission):
			printerr("Not a lower-route mission: ", mission)
			failed = true
			continue
		for policy in policies:
			if policy not in PROFILES and policy != "idle":
				printerr("Unknown policy: ", policy)
				failed = true
				continue
			for repeat in _repeats:
				var result := _run(db, mission, policy, _seed + repeat)
				var line := JSON.stringify(result)
				if (
					result.has("error")
					or not str(result.get("validation_errors", [])) in ["[]", ""]
				):
					failed = true

				runs += 1
				print("ASSAULT_BOT ", line)
	quit(int(failed or runs == 0))


func _run(db: GameDB, mission: String, policy: String, seed_id: int) -> Dictionary:
	var state := _prepare(db, mission, seed_id)
	if state == null:
		return {"error": "mission could not be prepared", "mission": mission}
	if not _campaign:
		return _day(db, mission, policy, seed_id, state)
	var days: Array[Dictionary] = []
	var failures: PackedStringArray = []
	for day in state.duration:
		var report := _day(db, mission, policy, seed_id, state)
		days.append(report)
		if report.has("error") or not str(report.get("validation_errors")) == "[]":
			failures.append("Invalid day %d" % (day + 1))
			break
		if state.phase in [CampaignState.Phase.VICTORY, CampaignState.Phase.DEFEAT]:
			break
		var restored := CampaignCodec.decode(CampaignCodec.encode(state), db)
		if restored == null or restored.day != day + 2 or not CampaignBattle.begin(restored, false):
			failures.append("Cannot resume after day %d" % (day + 1))
			break
		state = restored
	return {"mission": mission, "days": days, "validation_errors": failures}


func _day(
	db: GameDB, mission: String, policy: String, seed_id: int, state: CampaignState
) -> Dictionary:
	var replay := CampaignBattle.scenario(state, db)
	var config: Dictionary = replay.setup["campaign"]
	if _plan >= 0 and state.day == 1:
		config["fortress_director_v1"] = _plan
	if _legacy:
		replay.setup.erase("expedition_field_v1")
		config.erase("fortress_director_v1")
	var world := BattleSetup.from_replay(db, replay)
	if not world.attacker_controlled or world.assault_player == null:
		return {"error": "mission did not start an attack", "mission": mission}
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	var start_keep := world.siege.keep.hp
	var start_gate := gate.hp
	var start_attackers := world.alive_count(1)
	var start_defenders := world.alive_count(0)
	var start_engines := _active_engines(world)
	var origin: Dictionary[int, Vector2] = {}
	var max_engine_move := 0.0
	for engine in world.siege.machines:
		origin[engine.id] = engine.pos
	var deadline := world.siege.assault_end + SimWorld.TICK_RATE
	if _seconds > 0:
		deadline = mini(deadline, _seconds * SimWorld.TICK_RATE)
	var issued: Dictionary[int, bool] = {}
	var accepted_hires := 0
	var accepted_engine_orders := 0
	var breach_at := -1
	var passed_at := -1
	var min_gate := start_gate
	var min_keep := start_keep
	var sent := false
	for elapsed in deadline:
		if world.get_winner() != SimWorld.NO_WINNER:
			break
		var tick := world.tick + 1
		if policy != "idle" and elapsed == 0:
			accepted_engine_orders = _engines(world, replay, tick)
		if _camp and policy != "idle" and elapsed < StoryFieldCamp.BUILDINGS.size():
			_build(world, replay, tick, StoryFieldCamp.BUILDINGS[elapsed])
		if (
			policy != "idle"
			and elapsed % HIRE_INTERVAL == 0
			and _hire(world, replay, tick, elapsed / HIRE_INTERVAL)
		):
			accepted_hires += 1
		var attack := (
			policy == "rush"
			or (policy == "staged" and (breach_at >= 0 or elapsed >= STAGING_LIMIT))
		)
		if attack and (not sent or elapsed % ADVANCE_INTERVAL == 0):
			_advance(world, replay, tick, issued)
			sent = true
		world.step()
		for engine in world.siege.machines:
			var start: Vector2 = origin.get(engine.id, engine.pos)
			max_engine_move = maxf(max_engine_move, start.distance_to(engine.pos))
		if breach_at == -1:
			for section in wall.segments:
				if section.hp == 0:
					breach_at = world.tick
					break
		if passed_at == -1:
			var court := wall.courtyard_bounds()
			for squad in world.allied_squads(1):
				if squad.wall_section < 0 and court.has_point(squad.anchor):
					passed_at = world.tick
					break
		min_gate = mini(min_gate, gate.hp)
		min_keep = mini(min_keep, world.siege.keep.hp)
	var issues := Array(world.validate())
	if policy == "idle" and max_engine_move > 0.01:
		issues.append("A siege engine moved without orders.")
	if _verify and not _replay_matches(world, replay):
		issues.append("Serialized replay did not reproduce the final state.")
	var day := state.day
	if _campaign:
		if not CampaignBattle.settle(state, world) or not state.check_integrity():
			issues.append("Cannot settle battle or gold ledger mismatch.")
	var director := world.assault_player.director
	var lost := 0
	for work: SiegeMachine in world.assault_player.field_camp.entries.values():
		lost += int(not work.active())
	return {
		"day": day,
		"director": director.policy if director != null else -1,
		"defense_spent": director.spent if director != null else {},
		"defense_left": director.purse if director != null else -1,
		"camp_lost": lost,
		"mission": mission,
		"seed": seed_id,
		"challenge": _challenge,
		"policy": policy,
		"attacker_gold": world.assault_player.starting_gold,
		"reference_enemy_budget": world.assault_player.enemy_budget,
		"attacker_gold_remaining": world.assault_player.gold_left(),
		"camp_buildings": world.assault_player.field_camp.entries.size(),
		"camp_spent": world.assault_player.field_camp.spent,
		"prepaid_buildings": state.expedition_works.size(),
		"guard_response": world.assault_player.garrison_response != null,
		"starting_attackers": start_attackers,
		"starting_defenders": start_defenders,
		"remaining_attackers": world.alive_count(1),
		"remaining_defenders": world.alive_count(0),
		"starting_engines": start_engines,
		"remaining_engines": _active_engines(world),
		"max_engine_displacement": snappedf(max_engine_move, 0.01),
		"engine_orders_accepted": accepted_engine_orders,
		"hire_commands_accepted": accepted_hires,
		"hires_applied": world.assault_player.hired.size(),
		"gate_hp_start": start_gate,
		"gate_hp_low": min_gate,
		"keep_hp_start": start_keep,
		"keep_hp_low": min_keep,
		"breach_tick": breach_at,
		"inside_tick": passed_at,
		"winner": world.get_winner(),
		"tick": world.tick,
		"checksum": world.checksum(),
		"replay_checked": _verify,
		"validation_errors": issues,
	}


func _prepare(db: GameDB, mission: String, seed_id: int) -> CampaignState:
	var profile := StoryProfile.new()
	# Unlock along a valid catalog path; don't pretend previous missions really ran.
	# Every policy gets the stock roster of a fresh profile, without veteran carry-in.
	if not _path(db.story, db.story.start, mission, profile):
		return null
	var state := profile.prepare(db, mission)
	if state == null:
		return null
	state.seed_value = seed_id
	state.challenge = _challenge
	StoryAssault.fund(state, db)
	if _exposed:
		var wall := SiegeFortress.new(db.siege, db.siege.march_field())
		var rear := StoryAssault.camp_area(wall).end - Vector2(390.0, 570.0)
		if not StoryAssault.post(wall, state.roster, rear).is_empty():
			return null
	if _prebuild:
		for kind: StringName in StoryFieldCamp.BUILDINGS:
			var prep := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
			var at := _first_clear(prep, kind)
			if not ExpeditionPlan.buy(state, prep, kind, at).is_empty():
				return null
	return state if CampaignBattle.begin(state, false) else null


func _path(catalog: StoryCatalog, at: String, goal: String, profile: StoryProfile) -> bool:
	if at == goal:
		return true
	profile.completed.append(at)
	for next in catalog.next_after(at):
		if _path(catalog, next, goal, profile):
			return true
	profile.completed.remove_at(profile.completed.size() - 1)
	return false


func _active_engines(world: SimWorld) -> int:
	var count := 0
	for engine in world.siege.machines:
		if engine.active() and engine.profile.mode != &"camp":
			count += 1
	return count


func _engines(world: SimWorld, replay: Replay, tick: int) -> int:
	var count := 0
	var wall := world.siege.fortress
	for engine in world.siege.machines:
		if not engine.active() or engine.profile.mode == &"camp":
			continue
		var section := wall.gate_index
		if engine.profile.mode == &"access":
			section = maxi(0, section - wall.lane_stride)
		if _queue(world, replay, AssaultPlayerCommand.order_engine(tick, engine.id, section)):
			count += 1
	return count


func _build(world: SimWorld, replay: Replay, tick: int, kind: StringName) -> void:
	var at := _first_clear(world, kind)
	if at.is_finite():
		_queue(world, replay, AssaultPlayerCommand.build_camp(tick, kind, at))


static func _first_clear(world: SimWorld, kind: StringName) -> Vector2:
	var camp := world.assault_player.field_camp
	var area := StoryFieldCamp.zone(world).grow(-60.0)
	for column in floori(area.size.x / 120.0):
		for row in floori(area.size.y / 120.0):
			var at := area.position + Vector2(column, row) * 120.0
			if camp.blocker(world, kind, at).is_empty():
				return at
	return Vector2.INF


func _hire(world: SimWorld, replay: Replay, tick: int, choice: int) -> bool:
	for offset in HIRE_ORDER.size():
		var kind := HIRE_ORDER[(choice + offset) % HIRE_ORDER.size()]
		if not world.assault_player.offers.has(kind):
			continue
		var command := AssaultPlayerCommand.hire(tick, kind)
		if command.validate(world).is_empty():
			return _queue(world, replay, command)
	return false


func _advance(world: SimWorld, replay: Replay, tick: int, issued: Dictionary[int, bool]) -> void:
	for squad in world.allied_squads(1):
		if squad.routed or not squad.is_alive():
			continue
		if squad.order != SimSquad.Order.NONE and issued.has(squad.id):
			continue
		var point := world.siege.keep.point
		var command := AttackMoveCommand.create(tick, PackedInt32Array([squad.id]), point)
		if _queue(world, replay, command):
			issued[squad.id] = true


func _queue(world: SimWorld, replay: Replay, command: SimCommand) -> bool:
	if not world.queue_command(command):
		return false
	if _verify:
		replay.record(command)
	return true


func _replay_matches(original: SimWorld, replay: Replay) -> bool:
	var restored := Replay.from_json(replay.to_json())
	if restored == null or restored.commands.size() != replay.commands.size():
		return false
	var world := BattleSetup.from_replay(original.db, restored)
	var index := 0
	for elapsed in original.tick:
		while index < restored.commands.size() and restored.commands[index].queued_at == elapsed:
			if not world.queue_command(restored.commands[index]):
				return false
			index += 1
		world.step()
	return (
		index == restored.commands.size()
		and world.get_winner() == original.get_winner()
		and world.checksum() == original.checksum()
	)
