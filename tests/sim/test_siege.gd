extends TestCase
## Fortress collision, elevated combat, engines and the siege lifecycle in fixed ticks.

const FIELD := BattleSetup.FIELD
const ACTION := SiegeCommand.Action

var _db: GameDB
var _world: SimWorld
var _siege: SiegeBattle
var _wall: SiegeFortress


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_reset()


func _reset() -> void:
	_world = SimWorld.new(_db, 77, FIELD)
	_siege = SiegeBattle.new(_db.siege, FIELD)
	_world.siege = _siege
	_wall = _siege.fortress


func test_four_wall_states_and_breach_changes_squad_navigation() -> void:
	var section := _wall.segments[0]
	var squad := _spawn(&"gendarme", Vector2(870, section.center()))
	_spawn(&"militia", Vector2(2400, section.center()), 1)
	var destination := Vector2(1470, section.center())
	_world.queue_command(MoveCommand.create(1, [squad.id], destination))
	_run(120)
	assert_eq(section.state(), SiegeSegment.State.INTACT)
	assert_eq(squad.order, SimSquad.Order.MOVE, "blocked order stays active")
	assert_true(squad.anchor.x < _wall.x - _wall.half_width)
	_siege.damage_wall(_world, section, section.max_hp / 2)
	assert_eq(section.state(), SiegeSegment.State.DAMAGED)
	_siege.damage_wall(_world, section, section.max_hp / 3)
	assert_eq(section.state(), SiegeSegment.State.CRITICAL)
	assert_false(section.passable())
	_siege.damage_wall(_world, section, section.hp)
	assert_eq(section.state(), SiegeSegment.State.BREACHED)
	assert_true(section.passable())
	_run(160)
	# A squad of four riders at the field's edge stands a little inside it (0.17.0).
	assert_true(squad.anchor.distance_to(destination) < 24.0, "anchor %s" % squad.anchor)
	assert_true(squad.members[0].pos.x > _wall.x + _wall.half_width)
	assert_empty(_world.validate())


func test_gate_and_grate_are_independent_and_protect_the_passage() -> void:
	var gate := _wall.segments[_wall.gate_index]
	var from := _wall.face(gate, 0, 80)
	var to := _wall.face(gate, 1, 80)
	assert_true(_wall.ground_step(from, to, 11).x < _wall.x)
	_apply(ACTION.OPEN_GATE)
	assert_eq(gate.gate_state(), SiegeSegment.GateState.OPEN)
	assert_eq(_wall.ground_step(from, to, 11), to)
	_apply(ACTION.LOWER_GRATE)
	assert_eq(gate.gate_state(), SiegeSegment.GateState.SHUT)
	assert_true(gate.leaves_open)
	assert_true(_wall.ground_step(from, to, 11).x < _wall.x)
	_apply(ACTION.RAISE_GRATE)
	_spawn(&"militia", Vector2(450, 250))
	_spawn(&"militia", Vector2(2700, 590), 1)
	var squad := _spawn(&"gendarme", _wall.center(gate))
	_apply(ACTION.CLOSE_GATE)
	assert_eq(gate.gate_state(), SiegeSegment.GateState.OPEN, "cannot close through occupants")
	for rider in squad.members:
		Combat.apply_damage(_world, rider, rider.hp, from)
	_run(1)
	_apply(ACTION.CLOSE_GATE)
	assert_eq(gate.gate_state(), SiegeSegment.GateState.SHUT)


func test_off_axis_orders_route_through_the_open_gate_and_back() -> void:
	_apply(ACTION.OPEN_GATE)
	var squad := _spawn(&"gendarme", Vector2(900, 135))
	_spawn(&"militia", Vector2(2300, 600), 1)
	var outside := Vector2(1470, 110)
	_world.queue_command(MoveCommand.create(1, [squad.id], outside))
	_run(350)
	assert_true(squad.anchor.is_equal_approx(outside), "walked out through the gate")
	var inside := Vector2(760, 500)
	_world.queue_command(RetreatCommand.create(_world.tick + 1, [squad.id], inside))
	_run(410)
	assert_true(squad.anchor.is_equal_approx(inside), "retreated through the gate")
	assert_true(squad.members[0].pos.x < _wall.x)


func test_sortie_waits_at_the_closed_gate_then_moves_out() -> void:
	var gate := _wall.segments[_wall.gate_index]
	var rally := _wall.face(gate, 0, 135)
	var objective := _wall.face(gate, 1, 300)
	var riders := _spawn(&"gendarme", rally)
	_spawn(&"militia", Vector2(2400, 590), 1)
	var order := SortieCommand.from_rally(
		1, [riders.id], rally, objective, FormationPlan.Arrangement.LINE, false
	)
	assert_true(_world.queue_command(order))
	_run(110)
	assert_eq(riders.order, SimSquad.Order.ATTACK_MOVE)
	assert_true(riders.anchor.x < _wall.x)
	assert_true(_world.queue_command(SiegeCommand.create(_world.tick + 1, ACTION.OPEN_GATE)))
	_run(150)
	assert_true(riders.anchor.is_equal_approx(objective))


func test_ground_bolts_hit_masonry_but_wall_shooters_fire_over_it() -> void:
	var section := _wall.segments[0]
	var left := _spawn(&"arquebusier", _wall.face(section, 0, 85))
	var right := _spawn(&"militia", _wall.face(section, 1, 85), 1)
	var shooter := left.members[0]
	var target := right.members[0]
	var start_hp := target.hp
	_launch_direct(shooter, target, 5)
	_resolve_arrows(5)
	assert_eq(target.hp, start_hp, "closed wall absorbed the shot")
	_siege.mount(_world, left, section)
	assert_eq(shooter.z, _wall.height)
	assert_false(Combat.melee_possible(_world, shooter, target))
	_launch_direct(shooter, target, 5)
	_resolve_arrows(5)
	assert_true(target.hp < start_hp, "shot from the walk reached the field")
	_siege.damage_wall(_world, section, section.hp)
	assert_eq(shooter.z, 0.0)
	assert_eq(left.wall_section, -1)


func test_all_machine_types_approach_and_work_with_valid_terminal_states() -> void:
	for kind: StringName in _db.siege.machines:
		_reset()
		_spawn(&"militia", Vector2(500, 40))
		_spawn(&"militia", Vector2(2800, 600), 1)
		var section := _wall.segments[_wall.gate_index]
		var engine := _engine(kind, section.index)
		if engine.profile.mode == &"camp":
			var origin := engine.pos
			_run(60)
			assert_eq(engine.pos, origin)
			assert_eq(engine.shots, 0)
			engine.damage(engine.hp)
			assert_eq(engine.state, SiegeMachine.State.DESTROYED)
			continue
		var saw_work := false
		for tick in 340:
			_world.step()
			saw_work = saw_work or engine.state == SiegeMachine.State.WORK
			if engine.state == SiegeMachine.State.ACCESS or engine.shots > 0:
				break
		assert_true(saw_work, "%s reached work" % kind)
		assert_true(
			engine.state == SiegeMachine.State.ACCESS or engine.shots == 1,
			"%s performed its action" % kind
		)
		if engine.profile.mode == &"ram" or engine.profile.mode == &"dig":
			assert_true(section.hp < section.max_hp, "%s damaged the wall" % kind)
		if engine.profile.mode in [&"lob", &"bolt", &"ball"]:
			assert_false(_siege.shots.is_empty(), "%s launched artillery" % kind)
			_run(engine.profile.flight + 2)
			assert_true(section.hp < section.max_hp, "%s landed artillery" % kind)
		if engine.active():
			engine.damage(engine.hp)
			assert_eq(engine.state, SiegeMachine.State.DESTROYED, String(kind))
		else:
			assert_eq(engine.state, SiegeMachine.State.SPENT, String(kind))
		assert_empty(_world.validate(), String(kind))


func test_covered_ram_reduces_arrows_but_not_bolts() -> void:
	var engine := _engine(&"ram", _wall.gate_index)
	var initial := engine.hp
	engine.damage(80, true)
	var arrow_damage := initial - engine.hp
	engine.damage(80, false)
	assert_eq(arrow_damage, roundi(80 * engine.profile.cover))
	assert_eq(initial - arrow_damage - engine.hp, 80)


func test_ladder_climb_captures_wall_and_disables_tower_until_retake() -> void:
	var section := _wall.segments[1]
	var blue := _spawn(&"pikeman", _wall.face(section, 0, 18))
	_spawn(&"militia", Vector2(2700, 590), 1)
	var red := _spawn(&"swordsman", _wall.face(section, 1, 20), 1)
	var ladder := _engine(&"ladder", section.index)
	ladder.state = SiegeMachine.State.ACCESS
	_siege.build_tower(section.index, &"watch")
	var tower := _siege.tower_on(section.index)
	tower.ready_at = 10000
	_run(50)
	assert_eq(red.wall_section, section.index)
	assert_true(section.captured)
	tower.ready_at = 0
	_world.step()
	assert_eq(ladder.marked_until, 0, "captured tower is disabled")
	for unit in red.members:
		Combat.apply_damage(_world, unit, unit.hp, unit.pos)
	_apply(ACTION.MOUNT, section.index, [blue.id])
	_run(6)
	assert_eq(blue.wall_section, section.index)
	assert_false(section.captured)
	assert_eq(blue.members[0].z, _wall.height)
	assert_true(ladder.marked_until > _world.tick, "retaken tower resumed work")
	_apply(ACTION.PUSH, ladder.id, [blue.id])
	_run(1)
	assert_eq(ladder.state, SiegeMachine.State.DESTROYED)


func test_enemy_ladder_is_carried_by_spearmen_and_falls_with_them() -> void:
	_spawn(&"militia", Vector2(300, 40))
	var section := _wall.segments[1]
	var ladder := _siege.add_machine(&"ladder", section.index, _wall.face(section, 1, 420))
	var crew := LadderCrew.attach(_world, ladder)
	assert_eq(crew.def.id, &"spearman")
	assert_eq(crew.members.size(), crew.def.squad_size, "a squad of spearmen carries the ladder")
	assert_true(ladder.carried())
	ladder.damage(60)
	assert_eq(ladder.hp, ladder.profile.hp, "only the crew can be hit, not the ladder")
	var bearer := crew.members[0]
	var before := bearer.hp
	Combat.apply_damage(_world, bearer, 20, bearer.pos + Vector2.LEFT * 50.0)
	# +3 armor, then +20% health: (20 - 3) / 1.2 = 14.
	assert_eq(before - bearer.hp, 14, "carrying: armor +3 and health +20%")
	assert_eq(LadderCrew.damage(_db.siege, 20), 14)
	_run(40)
	assert_true(ladder.pos.distance_to(crew.anchor) < 1.0, "the ladder rides with its crew")
	assert_true(ladder.pos.x < _wall.face(section, 1, 420).x, "and moves towards the wall")
	for unit in crew.members:
		Combat.apply_damage(_world, unit, 10000, unit.pos)
	_run(2)
	assert_eq(ladder.state, SiegeMachine.State.DESTROYED, "the ladder falls with its crew")
	assert_empty(_world.validate())


func test_ladder_crew_sets_the_ladder_down_and_climbs_first() -> void:
	_spawn(&"militia", Vector2(300, 40))
	var section := _wall.segments[1]
	var ladder := _siege.add_machine(&"ladder", section.index, _wall.face(section, 1, 240))
	var crew := LadderCrew.attach(_world, ladder)
	var raised := false
	for tick in SimWorld.TICK_RATE * 40:
		_world.step()
		if ladder.state == SiegeMachine.State.ACCESS:
			raised = true
			break
	assert_true(raised, "the crew carried the ladder to the wall and raised it")
	assert_eq(crew.carried_engine, -1, "the crew let go of the ladder")
	var bearer := crew.members[0]
	var before := bearer.hp
	Combat.apply_damage(_world, bearer, 20, bearer.pos + Vector2.LEFT * 50.0)
	assert_eq(before - bearer.hp, 20, "no carrying bonus once the ladder is set")
	var climbed := false
	for tick in SimWorld.TICK_RATE * 4:
		_world.step()
		climbed = climbed or crew.wall_section == section.index
	assert_true(climbed, "the crew climbs its own ladder")


## Regression: squads inside the keep ordered against a ram at the closed gate walked to the
## wall and stood there for good (and a squad with a siege task never fought back). Foot
## shooters now climb the wall, swordsmen strike from the wall walk, riders are told to open
## the gate and freed.
func test_every_foot_squad_inside_the_keep_can_hit_a_ram_at_the_gate() -> void:
	for kind: StringName in [&"musketeer", &"archer", &"swordsman", &"gendarme"]:
		_reset()
		_spawn(&"militia", Vector2(2800, 600), 1)
		var gate := _wall.segments[_wall.gate_index]
		var squad := _spawn(kind, _wall.face(gate, 0, 120))
		var ram := _engine(&"ram", gate.index)
		ram.state = SiegeMachine.State.WORK
		ram.ready_at = 100000
		_apply(ACTION.ATTACK_ENGINE, ram.id, [squad.id])
		_run(SimWorld.TICK_RATE * 20)
		if kind == &"gendarme":
			assert_false(_siege.tasks.has(squad.id), "riders behind a shut gate are freed")
			assert_true("No way out" in " ".join(_siege.warning_log), "and told why")
		else:
			assert_true(ram.hp < ram.profile.hp, "%s damaged the ram" % kind)


func test_soldiers_hit_siege_engines_ten_percent_harder() -> void:
	assert_near(_db.siege.number("troop_engine_damage"), 1.1)
	var musket := _db.get_unit(&"musketeer")
	assert_eq(SiegeOrders.troop_damage(_siege, musket, 20, true), 22, "foot shots +10%")
	var sword := _db.get_unit(&"swordsman")
	assert_eq(SiegeOrders.troop_damage(_siege, sword, 20, false), 12, "blows -40%")
	var dragoon := _db.get_unit(&"dragoon")
	assert_eq(SiegeOrders.troop_damage(_siege, dragoon, 20, true), 12, "riders -40%")
	var ram := _db.siege.machines[&"ram"]
	assert_eq(ram.hp, 324, "ram health -10%")
	assert_eq(ram.damage, 108, "ram damage -10%")


func test_sapper_countermine_and_repair() -> void:
	var section := _wall.segments[1]
	var sapper := _spawn(&"sapper", _wall.face(section, 0, 17))
	_spawn(&"militia", Vector2(2700, 600), 1)
	var miner := _engine(&"miner", section.index)
	miner.state = SiegeMachine.State.WORK
	miner.ready_at = 190
	_apply(ACTION.COUNTERMINE, miner.id, [sapper.id])
	_run(45)
	assert_eq(miner.state, SiegeMachine.State.DESTROYED)
	assert_eq(miner.shots, 0)
	_siege.damage_wall(_world, section, 150)
	var before := section.hp
	_apply(ACTION.REPAIR, section.index, [sapper.id])
	_run(25)
	assert_true(section.hp > before)


func test_sappers_can_repair_a_damaged_emplacement() -> void:
	var section := _wall.segments[1]
	var defender := _spawn(&"sapper", _wall.face(section, 0, 17))
	_spawn(&"militia", Vector2(2700, 600), 1)
	_apply(ACTION.BUILD_TOWER, section.index, [], &"arrow")
	var tower := _siege.tower_on(section.index)
	tower.hp -= 45
	var damaged := tower.hp
	_apply(ACTION.REPAIR, section.index, [defender.id])
	_run(25)
	assert_true(tower.hp > damaged)
	assert_eq(section.hp, section.max_hp)


func test_tower_slots_allow_three_levels_with_one_branch() -> void:
	var section := _wall.segments[1]
	_apply(ACTION.BUILD_TOWER, section.index, [], &"cannon")
	var tower := _siege.tower_on(section.index)
	var damage := tower.damage_value(_siege.catalog)
	_apply(ACTION.UPGRADE_POWER, section.index)
	_apply(ACTION.UPGRADE_RANGE, section.index)
	assert_eq(tower.level, 2)
	assert_eq(tower.branch, SiegeTower.Branch.POWER)
	assert_true(tower.damage_value(_siege.catalog) > damage)
	_apply(ACTION.UPGRADE_POWER, section.index)
	_apply(ACTION.UPGRADE_POWER, section.index)
	assert_eq(tower.level, 3)
	assert_eq(tower.hp, tower.max_hp(_siege.catalog))
	_apply(ACTION.BUILD_TOWER, section.index, [], &"flame")
	assert_eq(_siege.tower_on(section.index), tower, "the spot is already taken")
	assert_eq(_siege.towers.size(), 1)


## The range branch used to add reach only, which changed no battle the probes played; it
## now adds upgrade_range_power damage per level as well (less than the power branch).
func test_the_range_branch_reaches_further_and_hits_a_little_harder() -> void:
	var catalog := _siege.catalog
	_apply(ACTION.BUILD_TOWER, 1, [], &"cannon")
	_apply(ACTION.BUILD_TOWER, 3, [], &"cannon")
	var ranged := _siege.tower_on(1)
	var powered := _siege.tower_on(3)
	var damage := ranged.damage_value(catalog)
	var reach := ranged.reach(catalog)
	for i in 2:
		_apply(ACTION.UPGRADE_RANGE, 1)
		_apply(ACTION.UPGRADE_POWER, 3)
	var share := 2.0 * catalog.number("upgrade_range_power")
	assert_eq(ranged.damage_value(catalog), roundi(damage * (1.0 + share)))
	assert_true(ranged.damage_value(catalog) > damage, "more damage")
	assert_true(ranged.reach(catalog) > reach, "longer reach")
	assert_true(powered.damage_value(catalog) > ranged.damage_value(catalog), "power hits harder")
	assert_eq(powered.reach(catalog), reach)


func test_mine_is_one_use_and_moat_slows() -> void:
	var section := _wall.segments[1]
	var other := _wall.segments[3]
	_spawn(&"militia", Vector2(450, 250))
	_apply(ACTION.BUILD_TRAP, section.index, [], &"mine")
	_apply(ACTION.BUILD_TRAP, other.index, [], &"moat")
	var mine := _siege.traps[section.index]
	var moat := _siege.traps[other.index]
	var raiders := _spawn(&"swordsman", mine.position, 1)
	var riders := _spawn(&"scout_rider", moat.position, 1)
	var health := _health(raiders)
	_world.step()
	assert_true(mine.spent)
	assert_true(_health(raiders) < health)
	var wading := riders.members.filter(
		func(rider: SimUnit) -> bool: return is_equal_approx(rider.slow_factor, moat.profile.speed)
	)
	assert_false(wading.is_empty(), "riders in the moat wade slowly")
	health = _health(raiders)
	_run(25)
	assert_eq(_health(raiders), health, "mine cannot fire twice")


## A mine waits for mine_crowd attackers: one blast on a lone scout wasted it (0.14.0).
func test_mine_waits_for_a_crowd() -> void:
	_spawn(&"militia", Vector2(450, 250))
	_apply(ACTION.BUILD_TRAP, 1, [], &"mine")
	var mine := _siege.traps[1]
	var scout := _spawn(&"scout_rider", mine.position, 1)
	for unit: SimUnit in scout.members.slice(1):
		unit.pos = Vector2(2800, 600)  # one rider steps on the mine, the rest stay far away
	_run(5)
	assert_false(mine.spent, "a lone rider does not set it off")
	assert_true(_siege.catalog.number("mine_crowd") > 1)


func _health(squad: SimSquad) -> int:
	var total := 0
	for unit in squad.members:
		total += unit.hp if unit.is_alive() else 0
	return total


func test_fire_spreads_through_wood_and_detonates_powder() -> void:
	var gate := _wall.segments[_wall.gate_index]
	# The store stands back in the courtyard now; bring it to the gate to test the spread.
	_siege.powder_position = Vector2(_wall.x - 82.0, gate.center() - 26.0)
	_spawn(&"militia", Vector2(440, 330))
	_spawn(&"militia", Vector2(2800, 610), 1)
	var barrel_guard := _spawn(&"gendarme", _siege.powder_position)
	var ram := _siege.add_machine(&"ram", gate.index, _wall.face(gate, 1, 47))
	ram.state = SiegeMachine.State.WORK
	ram.ready_at = 500
	SiegeHazards.ignite_engine(_world, _siege, ram)
	_run(180)
	assert_true(gate.hp < gate.max_hp, "burning ram ignited wooden gate")
	assert_true(ram.hp < ram.profile.hp)
	assert_eq(_siege.powder_hp, 0, "flames reached the powder store")
	assert_true(barrel_guard.members[0].hp < barrel_guard.def.max_hp)
	assert_true("Powder store exploded" in _siege.warning_log)


func test_cannon_ball_bounces_once_and_hits_units_in_its_path() -> void:
	_spawn(&"militia", Vector2(440, 70))
	var outer := _spawn(&"gendarme", Vector2(1570, 230), 1)
	var shift := 230.0 - outer.members[0].pos.y  # a squad of four (0.17.0): its first rider
	for rider in outer.members:  # stands in the ball's path
		rider.pos.y += shift
		rider.prev_pos = rider.pos
		_world.grid.move(rider)
	var initial := outer.members[0].hp
	var shot := SiegeShot.new(
		SiegeShot.Target.AREA, 0, Vector2(1300, 230), Vector2(1500, 230), 0, 1, 80
	)
	shot.radius = 15.0
	shot.bounces = true
	_siege.shots.append(shot)
	_world.step()
	assert_eq(_siege.shots.size(), 1)
	assert_eq(_siege.shots[0].kind, SiegeShot.Target.RICOCHET)
	assert_eq(outer.members[0].hp, initial)
	_run(6)
	# A rider takes combat.cavalry_missile_factor of a ball (0.19.0).
	var blow := maxi(1, roundi(40 * _world.db.rules.combat.cavalry_missile_factor))
	assert_eq(outer.members[0].hp, initial - blow)
	assert_true(_siege.shots.is_empty())


func test_dusk_repairs_fortifications_and_finishes_the_battle() -> void:
	var section := _wall.segments[0]
	_spawn(&"militia", Vector2(440, 70))
	_spawn(&"militia", Vector2(2800, 610), 1)
	_siege.damage_wall(_world, section, 170)
	var before := section.hp
	_siege.assault_end = 2
	_run(3)
	assert_eq(_siege.phase, SiegeBattle.Phase.NIGHT)
	assert_eq(_world.get_winner(), 0)
	_run(250)
	assert_eq(_siege.phase, SiegeBattle.Phase.FINISHED)
	assert_true(section.hp > before)
	assert_empty(_world.validate())


## The castle no longer falls the moment an attacker reaches it: he must hold it 45 s
## (SiegeKeep; test_siege_rules covers the timer and the blows).
func test_enemy_holding_the_keep_ends_the_assault() -> void:
	_spawn(&"militia", Vector2(610, 70))
	_spawn(&"militia", Vector2(_siege.objective_x - 20.0, 370), 1)
	_run(1)
	assert_eq(_world.get_winner(), SimWorld.NO_WINNER, "not at once")
	_run(_siege.keep.hold_ticks)
	assert_eq(_world.get_winner(), 1)
	assert_eq(_siege.phase, SiegeBattle.Phase.FINISHED)
	assert_empty(_world.validate())


func _spawn(kind: StringName, point: Vector2, team: int = 0) -> SimSquad:
	var squad := _world.spawn_squad(kind, team, point, Vector2.RIGHT if team == 0 else Vector2.LEFT)
	squad.stance = SimSquad.Stance.HOLD_GROUND
	return squad


func _engine(kind: StringName, section: int) -> SiegeMachine:
	var definition := _db.siege.machines[kind]
	var point := _wall.face(_wall.segments[section], 1, definition.reach + 18)
	return _siege.add_machine(kind, section, point)


func _run(ticks: int) -> void:
	for tick in ticks:
		_world.step()


func _apply(
	operation: SiegeCommand.Action,
	target: int = -1,
	ids: PackedInt32Array = [],
	profile: StringName = &""
) -> void:
	var command := SiegeCommand.create(_world.tick + 1, operation, target, ids, profile)
	assert_eq(command.validate(_world), "")
	command.apply(_world)


func _launch_direct(shooter: SimUnit, target: SimUnit, duration: int) -> void:
	var projectile := _world.projectiles.acquire()
	projectile.setup(_world.next_projectile_id(), shooter, target.pos, _world.tick, duration)
	projectile.target_height = target.z


func _resolve_arrows(ticks: int) -> void:
	var query: Array[SimUnit] = []
	for tick in ticks:
		_world.tick += 1
		Combat.resolve_impacts(_world, query)


func test_reconstructed_gate_clears_mechanism_failure_and_can_break_again() -> void:
	var gate := _wall.segments[_wall.gate_index]
	_siege.incidents = SiegeIncidents.new(_db.rules.events, {"gate_broken": true})
	_siege.incidents.install(_world)
	assert_true(gate.passable(), "traitors open it")
	_siege.damage_wall(_world, gate, gate.hp)
	assert_eq(gate.gate_state(), SiegeSegment.GateState.BROKEN)
	_siege.repair_wall(_world, gate, 100)
	assert_eq(gate.gate_state(), SiegeSegment.GateState.SHUT)
	assert_false(_siege.incidents.gate_broken)
	_siege.set_gate(_world, ACTION.OPEN_GATE)
	assert_true(gate.passable())
	_siege.set_gate(_world, ACTION.CLOSE_GATE)
	assert_false(gate.passable())
	_siege.damage_wall(_world, gate, gate.hp)
	assert_eq(gate.gate_state(), SiegeSegment.GateState.BROKEN)


func test_all_closed_sections_block_cavalry_including_section_eight() -> void:
	var wall := SiegeFortress.new(_db.siege, _db.siege.march_field())
	for section in wall.segments:
		for kind: StringName in [&"pikeman", &"scout_rider", &"gendarme"]:
			var radius := _db.get_unit(kind).radius
			var inside := wall.face(section, 0, 80.0)
			var outside := wall.face(section, 1, 80.0)
			assert_true(wall.ground_step(inside, outside, radius).x < wall.x)
			assert_true(wall.ground_step(outside, inside, radius).x > wall.x)


func test_dismount_lands_inside_and_avoids_occupied_formation() -> void:
	var section := _wall.segments[1]
	var point := _wall.face(section, 0, 55.0)
	var left := _world.spawn_squad(&"archer", 0, point, Vector2.RIGHT, 4)
	var right := _world.spawn_squad(&"archer", 0, point + Vector2(-200.0, 0.0), Vector2.RIGHT, 4)
	assert_true(_siege.mount(_world, left, section))
	assert_true(_siege.mount(_world, right, section))
	_siege.dismount(_world, left, 0)
	_siege.dismount(_world, right, 0)
	for a in left.members:
		assert_true(a.pos.x + a.def.radius < _wall.x - _wall.half_width)
		for b in right.members:
			assert_true(a.pos.distance_to(b.pos) >= a.def.radius + b.def.radius)


func test_order_moves_grounded_swordsmen_clear_after_coming_off_the_wall() -> void:
	var section := _wall.segments[1]
	_spawn(&"militia", Vector2(2400, section.center()), 1)
	var sword := _spawn(&"swordsman", _wall.face(section, 0, 110.0))
	assert_true(_siege.mount(_world, sword, section))
	var at := _wall.face(section, 0, 185.0)
	assert_true(_world.queue_command(MoveCommand.create(1, [sword.id], at)))
	_run(220)
	assert_eq(sword.wall_section, -1)
	assert_true(sword.anchor.distance_to(at) < 10.0, str(sword.anchor))
	for member in sword.members:
		assert_eq(member.z, 0.0)
		assert_false(member.rampart_slot.is_finite())
		assert_true(member.pos.x < _wall.x - _wall.half_width)


func test_a_ground_move_onto_the_masonry_keeps_swordsmen_on_their_side() -> void:
	var section := _wall.segments[1]
	_spawn(&"militia", Vector2(2400, section.center()), 1)
	var sword := _spawn(&"swordsman", _wall.face(section, 0, 120.0))
	var lip := Vector2(_wall.x + 3.0, section.center())
	assert_true(_world.queue_command(MoveCommand.create(1, [sword.id], lip)))
	_run(220)
	var inner_edge := _wall.x - _wall.half_width - sword.def.radius
	assert_true(sword.anchor.x < inner_edge - 1.0, "leave a margin for the formation")
	assert_true(sword.anchor.x > inner_edge - 8.0, "move to the safe edge, not away from the wall")
	assert_eq(sword.order, SimSquad.Order.NONE)
	assert_false(_siege.warning_log.has("A squad cannot get through the wall: open the gate"))
	var courtyard := _wall.face(section, 0, 185.0)
	assert_true(_world.queue_command(MoveCommand.create(_world.tick + 1, [sword.id], courtyard)))
	_run(220)
	assert_true(sword.anchor.distance_to(courtyard) < 10.0, str(sword.anchor))


func test_swordsmen_walk_around_the_inner_end_of_a_joined_wall() -> void:
	var section := _wall.segments[1]
	_spawn(&"militia", Vector2(2400, section.center()), 1)
	var junction := _siege.works.snap(_wall.face(section, 0, 75.0), true)
	assert_true(_siege.works.build_wall(junction, true) != null)
	var start := _wall.face(section, 0, 22.0) + Vector2.UP * 49.0
	var sword := _spawn(&"swordsman", start)
	var at := start + Vector2.DOWN * 98.0
	assert_true(_world.queue_command(MoveCommand.create(1, [sword.id], at)))
	_run(480)
	assert_true(sword.anchor.distance_to(at) < 10.0, str(sword.anchor))
	for member in sword.members:
		assert_true(member.pos.x + member.def.radius <= _wall.x - _wall.half_width)


func test_packed_posts_on_twelve_and_thirteen_do_not_stack_at_map_edge() -> void:
	var wall := SiegeFortress.new(_db.siege, _db.siege.march_field())
	for label: int in [12, 13]:
		var point := wall.face(wall.segments[label - 1], 0, 170.0)
		var used := PackedVector2Array()
		for i in 25:
			var destination := CampaignDeployment.field_post(wall, point, i, 25)
			assert_false(used.has(destination), "duplicate muster post on section %d" % label)
			assert_true(wall.bounds.has_point(destination))
			assert_true(destination.x < wall.x - wall.half_width)
			used.append(destination)
