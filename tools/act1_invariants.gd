extends SceneTree
## Bounded native-only invariant probe for an authored Act I first daylight battle.
## godot --headless --path . -s res://tools/act1_invariants.gd -- [--scene=raven_keep]
##     [--ticks=81] [--no-prep]
## The monitor can also check other days and raids: feed it a fresh admitted owner and then
## every newly published tick, never a display interpolation or a skipped batch.

const Play = preload("res://tools/act1_play.gd")
const AssaultBot = preload("res://tools/act1_assault_bot.gd")
const PHASE = CampaignState.Phase


class Travel:
	var anchor: Vector2
	var goal: Vector2
	var order: SimSquad.Order
	var since: int

	func _init(squad: SimSquad, tick: int) -> void:
		anchor = squad.anchor
		goal = squad.order_point
		order = squad.order
		since = tick

	func progressed(squad: SimSquad) -> bool:
		return (
			order != squad.order
			or not goal.is_equal_approx(squad.order_point)
			or anchor.distance_to(squad.anchor) >= SquadAI.STALL_PROGRESS
		)


class NativeProbe:
	var _runner: SimRunner
	var _owner: SiegeSession
	var _generation: int = 0
	var _last_tick: int = -1
	var _travels: Dictionary[int, Travel] = {}
	var _stall_ticks: int

	func _init(stall_ticks: int = SquadAI.STALL_TICKS) -> void:
		_stall_ticks = maxi(1, stall_ticks)

	func begin(runner: SimRunner, campaign: CampaignState) -> PackedStringArray:
		if (
			_runner != null
			or runner.live == null
			or runner.world.tick != 0
			or campaign.phase not in [PHASE.ASSAULT, PHASE.RAID]
		):
			return PackedStringArray(["probe requires a fresh admitted C++ campaign battle"])
		_runner = runner
		_owner = runner.live.owner
		_generation = runner.world.cpp_generation
		var problems := _observe()
		problems.append_array(campaign.audit())
		var opening := opening_outcome(runner.world, _owner.frame())
		if not opening.is_empty():
			problems.append(opening)
		return problems

	func tick() -> PackedStringArray:
		if _runner == null:
			return PackedStringArray(["probe has no admitted C++ battle"])
		return _observe()

	func _observe() -> PackedStringArray:
		var world := _runner.world
		var live := _runner.live
		if (
			_runner.is_running()
			or live == null
			or _owner == null
			or _generation <= 0
			or live.owner != _owner
			or world.cpp_owner != _owner
			or world.cpp_generation != _generation
			or world.cpp_failed
			or not live.stopped.is_empty()
			or live.applied != world.tick
			or world.cpp_ticks != world.tick
			or live.winner != world.get_winner()
		):
			return PackedStringArray(["no continuous published C++ owner at t%d" % world.tick])
		if world.tick != _last_tick + 1:
			return PackedStringArray(
				["expected consecutive native publication after t%d" % _last_tick]
			)
		_last_tick = world.tick
		var issues := world.validate()
		issues.append_array(_extra_health(world.siege))
		for unit in world.units:
			var problem := ground_overlap(world, unit)
			if not problem.is_empty():
				issues.append("body %d %s" % [unit.id, problem])
		if world.get_winner() == SimWorld.NO_WINNER:
			issues.append_array(travel_issues(world))
		return issues

	## A real result may be legal on the first tick: only the unticked opening is forbidden.
	static func opening_outcome(world: SimWorld, frame: Dictionary) -> String:
		if world.tick != 0:
			return ""
		if world.get_winner() != SimWorld.NO_WINNER:
			return "world declares a winner before the first battle tick"
		if frame.get("tick") != 0 or not frame.has("winner"):
			return "C++ opening publication is missing its tick or winner"
		if frame["winner"] != SimWorld.NO_WINNER:
			return "C++ owner declares a winner before the first battle tick"
		return ""

	static func _extra_health(siege: SiegeBattle) -> PackedStringArray:
		var problems := PackedStringArray()
		if siege.keep.hp < 0:
			problems.append("keep has negative HP")
		if siege.powder_hp < 0:
			problems.append("powder store has negative HP")
		if siege.fortress.ring != null:
			for section in siege.fortress.ring.pieces:
				if section.hp < 0:
					problems.append("ring wall %d has negative HP" % section.index)
		if siege.ring_turrets != null:
			for tower in siege.ring_turrets.towers:
				if tower.hp < 0:
					problems.append("ring tower %d has negative HP" % tower.site)
		for building in siege.works.buildings:
			if building.hp < 0:
				problems.append("field building %s has negative HP" % building.kind)
		for trap: SiegeTrap in siege.traps.values():
			if trap.hp < 0:
				problems.append("trap at section %d has negative HP" % trap.section)
		return problems

	static func ground_overlap(world: SimWorld, unit: SimUnit) -> String:
		if (
			not unit.is_alive()
			or not unit.pos.is_finite()
			or unit.def.flyer
			or unit.z > 0.0
			or unit.rampart_slot.is_finite()
		):
			return ""
		var point := unit.pos
		# Exact bank touches are not penetration; bridges and fords are gaps in these areas.
		var water_radius := maxf(0.0, unit.def.radius - FrontWater.CLEARANCE)
		if world.water != null and world.water.wet(point, water_radius):
			return "overlaps blocked water"
		var siege := world.siege
		if siege == null:
			return ""
		var squad := world.get_squad(unit.squad_id)
		if unit.def.burrower and squad != null and squad.tunnel_open:
			return ""  # tunneling bypasses masonry, not the water test above
		var radius := maxf(0.0, unit.def.radius - SiegeRing.CLEARANCE)
		var fort := siege.fortress
		if not fort._front_step(point, point, radius).is_equal_approx(point):
			return "overlaps the front curtain outside an open gate or breach"
		if fort.ring != null and fort.ring._first_contact(point, point, radius) < 1.0:
			return "overlaps a solid ring wall"
		for area in siege.works.solids():
			if area.grow(radius).has_point(point):
				return "overlaps a solid field fortification"
		return ""

	## Report stationary explicit travel, not an idle formation or a route that detours.
	func travel_issues(world: SimWorld) -> PackedStringArray:
		var next: Dictionary[int, Travel] = {}
		var issues := PackedStringArray()
		for squad in world.squads:
			if not _travels_on_ground(world, squad):
				continue
			var sample: Travel = _travels.get(squad.id)
			if sample == null or sample.progressed(squad):
				sample = Travel.new(squad, world.tick)
			next[squad.id] = sample
			if world.tick - sample.since >= _stall_ticks:
				issues.append(
					(
						"squad %d has a travel order without progress for %d ticks"
						% [squad.id, world.tick - sample.since]
					)
				)
		_travels = next
		return issues

	static func _travels_on_ground(world: SimWorld, squad: SimSquad) -> bool:
		if (
			not squad.is_alive()
			or squad.routed
			or squad.autonomous_guard
			or squad.def.flyer
			or squad.wall_section >= 0
			or squad.climb_machine >= 0
			or squad.carried_engine >= 0
			or squad.tunnel_open
			or squad.mode not in [SimSquad.Mode.ADVANCE, SimSquad.Mode.RETREAT]
			or (
				squad.order
				not in [SimSquad.Order.MOVE, SimSquad.Order.ATTACK_MOVE, SimSquad.Order.RETREAT]
			)
			or not squad.order_point.is_finite()
			or squad.anchor.distance_to(squad.order_point) <= SquadAI.STALL_PROGRESS
		):
			return false
		if (
			world.siege != null
			and (world.siege.tasks.has(squad.id) or SquadAI._wait_for_allied_gate(world, squad))
		):
			return false
		for member in squad.members:
			if (
				member.is_engaged()
				or (
					member.state
					in [SimUnit.State.ATTACKING, SimUnit.State.BRACING, SimUnit.State.WITHDRAWING]
				)
			):
				return false
		return true


func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	var mission := "raven_keep"
	var ticks := SquadAI.STALL_TICKS + 1
	var prep := true
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scene="):
			mission = arg.trim_prefix("--scene=")
		elif arg.begins_with("--ticks="):
			var value := arg.trim_prefix("--ticks=")
			ticks = value.to_int() if value.is_valid_int() else 0
		elif arg == "--no-prep":
			prep = false
		else:
			_fail("unexpected argument %s" % arg)
			return
	if ticks <= 0:
		_fail("--ticks must be positive")
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	if (
		not db.is_valid()
		or not db.story.nodes.has(mission)
		or DataConvert.to_int(db.story.nodes[mission].get("act", 1)) != 1
	):
		_fail("unknown or invalid Act I scene %s" % mission)
		return
	var story := StoryProfile.new()
	story.completed = Play.new(db)._predecessor(mission)
	var state := story.prepare(db, mission)
	if state == null:
		_fail("the authored route did not prepare %s" % mission)
		return
	var economy := state.audit()
	if not economy.is_empty():
		_fail("starting economy: " + economy[0])
		return
	if prep and not state.story_assault:
		StoryBot.prepare(db, state)
	if not CampaignBattle.begin(state, false):
		_fail("the campaign refused to begin the battle")
		return
	_play(state, db, ticks, prep)


func _play(state: CampaignState, db: GameDB, limit: int, prep: bool) -> void:
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	var admitted := (
		runner.begin_assault(state, 44415)
		if state.story_assault
		else runner.begin_defense(state, 44415)
	)
	if not admitted:
		_fail("t0 admission refused: " + SimRoute.refusal(world, true))
		return
	var probe := NativeProbe.new()
	var first := probe.begin(runner, state)
	if not first.is_empty():
		_fail("t0: " + " · ".join(first))
		return
	var bot: AssaultBot = AssaultBot.new(replay) if state.story_assault else null
	while world.tick < limit and world.get_winner() == SimWorld.NO_WINNER:
		if bot != null:
			bot.act(runner)
		runner.start(1)
		runner.collect()
		var issues := probe.tick()
		if not issues.is_empty():
			_fail("t%d: %s" % [world.tick, " · ".join(issues)])
			return
	var terminal := world.get_winner() != SimWorld.NO_WINNER
	if terminal and not _settle(state, runner):
		return
	print(
		(
			"%s d%d: %d/%d native ticks (generation %d, preparation %s, %s)"
			% [
				state.story_id,
				state.day,
				world.cpp_ticks,
				world.tick,
				world.cpp_generation,
				"yes" if prep and not state.story_assault else "no",
				"native outcome settled" if terminal else "bounded slice only"
			]
		)
	)
	quit(0)


func _settle(state: CampaignState, runner: SimRunner) -> bool:
	if not runner.live.settle(state, runner.world):
		_fail("t%d: campaign refused the native outcome" % runner.world.tick)
		return false
	var economy := state.audit()
	if not economy.is_empty():
		_fail("t%d: settlement ledger: %s" % [runner.world.tick, economy[0]])
		return false
	return true


func _fail(reason: String) -> void:
	printerr("Act I invariant check: " + reason)
	quit(1)
