extends SceneTree
## Plays the written battles of the prologue (data/prologue.json) on the C++ owner with the
## scripted garrison and prints how each ended: the outcome, the losses, the walls and the
## cost of a tick. When the order to leave comes, the bot opens the western gates and sends
## everyone to the fork.
## Usage: godot --headless --path . -s res://tools/prologue_play.gd -- [--scene=union_siege]
##   [--day=8] [--challenge=-1,0,1] [--stay] (ignore the order to leave) [--idle] (no morning
##   purchases) [--clock=1200] (another length of the battle, seconds) [--trace] (a line every
##   half a minute)

const SCENES: Array[String] = ["bruno_drill", "gang_hunt", "caravan", "union_siege"]
const PULSE: int = 20

var db: GameDB
var stay: bool = false
var idle: bool = false
var trace: bool = false
var clock: int = 0
var _generation: int = 0


func _initialize() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		print("\n".join(db.story.errors))
		quit(1)
		return
	var scenes := SCENES.duplicate()
	var days := PackedInt32Array()
	var levels := PackedInt32Array([-1, 0, 1])
	for arg in OS.get_cmdline_user_args():
		var value := arg.get_slice("=", 1)
		if arg.begins_with("--scene="):
			scenes = [value]
		elif arg.begins_with("--day="):
			days.append(value.to_int())
		elif arg.begins_with("--challenge="):
			levels.clear()
			for part in value.split(","):
				levels.append(part.to_int())
		elif arg.begins_with("--clock="):
			clock = value.to_int()
		stay = stay or arg == "--stay"
		idle = idle or arg == "--idle"
		trace = trace or arg == "--trace"
	for id: String in scenes:
		for level in levels:
			_scene(id, level, days)
	quit()


func _scene(id: String, level: int, days: PackedInt32Array) -> void:
	var profile := StoryProfile.new()
	for before in db.story.prologue:
		if before == id:
			break
		profile.prologue_done.append(before)
	var state := profile.prepare(db, id)
	ChallengeLevel.choose(state, level)
	while state.phase == CampaignState.Phase.MORNING:
		if SceneCalendar.quiet(state):
			if not idle:
				StoryBot.prepare(db, state)
			SceneCalendar.rest(state)
		elif not days.is_empty() and state.day not in days:
			SceneCalendar.rest(state)
		else:
			if not idle and not db.story.nodes[id].has("party"):
				StoryBot.prepare(db, state)
			if not _battle(state, level):
				return
		if state.phase != CampaignState.Phase.NIGHT or not state.advance():
			return


func _battle(state: CampaignState, level: int) -> bool:
	var name := "%s d%d level %d" % [state.story_id, state.day, level]
	if not CampaignBattle.begin(state, false):
		print("%s: the campaign refused" % name)
		return false
	var source := CampaignBattle.scenario(state, db)
	if clock > 0:
		(source.setup["campaign"] as Dictionary)["clock"] = clock
	var world := BattleSetup.from_replay(db, source)
	var runner := SimRunner.new(world, false)
	_generation += 1
	if not runner.begin_defense(state, _generation):
		print("%s: refused: %s" % [name, SimRoute.refusal(world, true)])
		return false
	var start := _count(world, 0)
	var walls := _walls(world)
	var worst := 0
	var most := 0
	var usec := 0
	var gold := state.gold
	while runner.live.winner == SimWorld.NO_WINNER and runner.live.stopped.is_empty():
		_orders(runner)
		runner.start(PULSE)
		runner.collect()
		if runner.last_tick_count == 0:
			break
		usec += runner.last_job_usec
		worst = maxi(worst, runner.last_job_usec / runner.last_tick_count)
		most = maxi(most, _count(world, 1))
		if trace and world.tick % 600 == 0:
			_trace(world)
	if not runner.live.stopped.is_empty():
		print("%s: STOPPED %s" % [name, runner.live.stopped])
		return false
	var problems := world.validate()
	if not problems.is_empty():
		print("%s: validate: %s" % [name, problems[0]])
	var script := world.siege.scripted
	print(
		(
			(
				"%s: winner %d %s at %ds · gold left %d · garrison %d -> %d · away %d/%d"
				+ " · walls %d%% -> %d%% · keep %d · enemies at once %d"
				+ " · tick %.1f ms mean, %.1f ms worst (of %d)"
			)
			% [
				name,
				world.get_winner(),
				ScriptedBattle.Outcome.keys()[script.outcome] if script != null else "-",
				world.tick / SimWorld.TICK_RATE,
				gold,
				start,
				_count(world, 0),
				script.away if script != null else 0,
				script.people if script != null else 0,
				walls,
				_walls(world),
				world.siege.keep.hp,
				most,
				usec / 1000.0 / maxi(1, world.tick),
				worst / 1000.0,
				world.tick
			]
		)
	)
	print("   fallen: %s" % _fallen(world))
	if not runner.live.settle(state, world):
		print("%s: the campaign could not settle the outcome" % name)
		return false
	print(
		(
			"   -> %s %s · %s"
			% [CampaignState.Phase.keys()[state.phase], state.scene_end, state.summary]
		)
	)
	return true


func _orders(runner: SimRunner) -> void:
	var world := runner.world
	var script := world.siege.scripted
	if stay or script == null or world.tick % 100 >= PULSE:
		return
	if script.goal != ScriptedBattle.Goal.STAND:
		_errand(runner)
		return
	if not script.open or world.tick % 200 >= PULSE:
		return
	var fort := world.siege.fortress
	for gate in fort.all_gates:
		var western := gate.gate and fort.center(gate).x < world.siege.keep.point.x
		if gate.hp > 0 and not gate.leaves_open and western:
			_give(
				runner,
				SiegeCommand.create(world.tick + 1, SiegeCommand.Action.OPEN_GATE, gate.index)
			)
	var ids := PackedInt32Array()
	for squad in world.squads:
		if squad.team == 0 and squad.is_alive() and not squad.routed:
			ids.append(squad.id)
	if not ids.is_empty():
		_give(runner, MoveCommand.create(world.tick + 1, ids, script.exit_point))


## A sortie: the eastern gate opens and everyone goes for the nearest enemy, or to the caravan.
func _errand(runner: SimRunner) -> void:
	var world := runner.world
	var fort := world.siege.fortress
	var gate := fort.segments[fort.gate_index]
	if gate.hp > 0 and not gate.leaves_open:
		_give(
			runner, SiegeCommand.create(world.tick + 1, SiegeCommand.Action.OPEN_GATE, gate.index)
		)
	var target := fort.face(gate, 1, 300.0)
	if world.opening != null:
		target = world.opening.point
	else:
		var near := INF
		for squad in world.squads:
			var gap := squad.anchor.distance_squared_to(target)
			if squad.team == 1 and squad.is_alive() and gap < near:
				near = gap
				target = squad.anchor
	var ids := PackedInt32Array()
	for squad in world.squads:
		if squad.team == 0 and squad.is_alive() and not squad.routed:
			if not squad.def.has_tag(&"civilian"):
				ids.append(squad.id)
	if not ids.is_empty():
		_give(runner, AttackMoveCommand.create(world.tick + 1, ids, target))


func _give(runner: SimRunner, order: SimCommand) -> void:
	var problem := order.validate(runner.world)
	if problem.is_empty() and not runner.queue_command(order):
		problem = runner.live.refusal()
	if trace and not problem.is_empty():
		print("      refused %s: %s" % [order.get_kind(), problem])


func _trace(world: SimWorld) -> void:
	var script := world.siege.scripted
	if world.opening != null:
		print(
			(
				"      caravan %s escorted %s blocked %s"
				% [world.opening.point, world.opening.escorted, world.opening.blocked]
			)
		)
	if script != null and script.goal != ScriptedBattle.Goal.STAND:
		var kinds := {}
		for squad in world.squads:
			if squad.is_alive():
				var key := "%d %s" % [squad.team, squad.def.id]
				kinds[key] = DataConvert.to_int(kinds.get(key)) + squad.members.size()
		print("      %s" % kinds)
	print(
		(
			"    %4ds ours %d enemies %d dead %d keep %d walls %d%% away %d west %d"
			% [
				world.tick / SimWorld.TICK_RATE,
				_count(world, 0),
				_count(world, 1),
				world.corpses.size(),
				world.siege.keep.hp,
				_walls(world),
				script.away if script != null else 0,
				_west(world)
			]
		)
	)


## Attackers west of the castle, on the way out.
static func _west(world: SimWorld) -> int:
	var total := 0
	for unit in world.units:
		var there := unit.pos.x < world.siege.fortress.yard.position.x
		total += int(unit.team == 1 and unit.hp > 0 and there)
	return total


static func _count(world: SimWorld, team: int) -> int:
	var total := 0
	for unit in world.units:
		total += int(unit.team == team and unit.hp > 0)
	return total


static func _walls(world: SimWorld) -> int:
	var hp := 0
	var full := 0
	var fort := world.siege.fortress
	var pieces: Array[SiegeSegment] = fort.segments.duplicate()
	if fort.ring != null:
		pieces.append_array(fort.ring.pieces)
	for piece in pieces:
		hp += maxi(0, piece.hp)
		full += piece.max_hp
	return hp * 100 / maxi(1, full)


## Walls and towers that no longer stand at the battle's end, and walls at half health or less.
static func _fallen(world: SimWorld) -> String:
	var fort := world.siege.fortress
	var pieces: Array[SiegeSegment] = fort.segments.duplicate()
	if fort.ring != null:
		pieces.append_array(fort.ring.pieces)
	var gone := 0
	var hurt := 0
	for piece in pieces:
		gone += int(piece.max_hp > 0 and piece.hp <= 0)
		hurt += int(piece.hp > 0 and piece.hp * 2 <= piece.max_hp)
	var towers := 0
	for tower: SiegeTower in world.siege.towers.values():
		towers += int(tower.hp <= 0)
	return (
		"%d of %d walls gone, %d half broken, %d of %d towers"
		% [gone, pieces.size(), hurt, towers, world.siege.towers.size()]
	)
