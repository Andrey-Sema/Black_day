extends SceneTree
## Tick cost of a big garrison on the C++ owner (docs/BALANCE.md, big garrison): an Act 1
## story defense starts from its route of won scenes, the roster is topped up to --soldiers
## fit soldiers (a mix of melee and shooters, past the squad cap: this measures the core, not
## the campaign), the scripted bot posts its shooters, and the day's ordinary assault runs on
## the native owner (SimRunner.begin_defense) one tick a job. Prints the wall time of each job:
## mean, 95th percentile and worst, against the 50 ms budget of a tick, with the soldiers alive.
## Usage: godot --headless --path . -s res://tools/garrison_tick.gd -- [--scene=bellfoundry]
##   [--soldiers=550] [--ticks=2400] [--day=1]

const MIX: Array[StringName] = [
	&"pikeman", &"archer", &"swordsman", &"crossbowman", &"militia", &"arquebusier"
]
const BUDGET_USEC: int = 50000
const GENERATION: int = 52000

var db: GameDB


func _initialize() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		quit(1)
		return
	var scene := "bellfoundry"
	var soldiers := 550
	var ticks := 2400
	var day := 1
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scene="):
			scene = arg.trim_prefix("--scene=")
		elif arg.begins_with("--soldiers="):
			soldiers = arg.trim_prefix("--soldiers=").to_int()
		elif arg.begins_with("--ticks="):
			ticks = arg.trim_prefix("--ticks=").to_int()
		elif arg.begins_with("--day="):
			day = maxi(1, arg.trim_prefix("--day=").to_int())
	_measure(scene, soldiers, ticks, day)
	quit()


func _measure(scene: String, soldiers: int, ticks: int, day: int) -> void:
	var profile := StoryProfile.new()
	profile.completed = preload("res://tools/act1_route.gd").predecessors(db.story, scene)
	var state := profile.prepare(db, scene)
	if state == null:
		print("%s could not be prepared" % scene)
		return
	state.day = mini(day, state.duration)
	StoryBot.prepare(db, state)
	var index := 0
	while state.fit_count() < soldiers:
		state.reinforce(db.get_unit(MIX[index % MIX.size()]))
		index += 1
	StoryBot.post_unassigned_shooters(db, state)
	if not CampaignBattle.begin(state, false):
		print("the campaign refused to begin the battle")
		return
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, GENERATION):
		var reason: String = preload("res://tools/defense_refusal.gd").first(
			state, db, GENERATION + 1
		)
		print(
			(
				"the C++ owner refused the day: %s"
				% (reason if reason else SimRoute.refusal(world, true))
			)
		)
		return
	var costs := PackedInt32Array()
	var peak := Vector2i.ZERO
	while costs.size() < ticks and world.get_winner() == SimWorld.NO_WINNER:
		runner.start(1)
		runner.collect()
		if runner.last_tick_count == 0:
			break
		costs.append(runner.last_job_usec)
		var alive := _alive(world)
		if alive.x + alive.y > peak.x + peak.y:
			peak = alive
	_report(scene, state, world, costs, peak)


func _alive(world: SimWorld) -> Vector2i:
	var alive := Vector2i.ZERO
	for squad in world.squads:
		if squad.def.civilian:
			continue
		if squad.team == 0:
			alive.x += squad.members.size()
		elif squad.team == 1:
			alive.y += squad.members.size()
	return alive


func _report(
	scene: String, state: CampaignState, world: SimWorld, costs: PackedInt32Array, peak: Vector2i
) -> void:
	if costs.is_empty():
		print("no ticks ran")
		return
	var sorted := costs.duplicate()
	sorted.sort()
	var total := 0
	var over := 0
	for cost in costs:
		total += cost
		over += int(cost > BUDGET_USEC)
	print(
		(
			(
				"| %s d%d | %d squads, %d fit | %d ticks (C++ %d) | peak %d ours, %d theirs"
				+ " | mean %.2f ms | p95 %.2f ms | worst %.2f ms | over 50 ms: %d |"
			)
			% [
				scene,
				state.day,
				state.roster.size(),
				state.fit_count(),
				costs.size(),
				world.cpp_ticks,
				peak.x,
				peak.y,
				total / 1000.0 / costs.size(),
				sorted[sorted.size() * 95 / 100] / 1000.0,
				sorted[-1] / 1000.0,
				over,
			]
		)
	)
