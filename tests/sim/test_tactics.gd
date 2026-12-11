extends TestCase
## Squad tactics (0.15.0, rules.json "tactics"): weapon-fit target choice, dropping broken
## enemies, cycle charges of shock cavalry, lines guarding shooters, wild troops and the blow
## of a fallen leader.

const FIELD := Rect2(0, 0, 2400, 900)

var _db: GameDB
var _world: SimWorld


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_world = SimWorld.new(_db, 7, FIELD)
	_world.morale = BattleMorale.new()


func test_knights_ride_past_set_pikes_to_the_militia() -> void:
	var knights := _spawn(&"gendarme", Vector2(600, 450), 0)
	_spawn(&"pikeman", Vector2(900, 380), 1)
	var militia := _spawn(&"militia", Vector2(905, 540), 1)
	assert_eq(_pick(knights), militia.id)


func test_without_morale_the_old_nearest_rule_holds() -> void:
	_world.morale = null
	var knights := _spawn(&"gendarme", Vector2(600, 450), 0)
	var pikes := _spawn(&"pikeman", Vector2(900, 400), 1)
	_spawn(&"militia", Vector2(910, 540), 1)
	assert_eq(_pick(knights), pikes.id)


func test_archers_shoot_the_unarmoured_before_plate() -> void:
	var bows := _spawn(&"archer", Vector2(600, 450), 0)
	_spawn(&"greatsword", Vector2(880, 400), 1)
	var militia := _spawn(&"militia", Vector2(890, 520), 1)
	assert_eq(_pick(bows), militia.id)


func test_a_broken_enemy_is_left_for_a_fresh_one() -> void:
	var line := _spawn(&"swordsman", Vector2(600, 450), 0)
	var broken := _spawn(&"militia", Vector2(760, 450), 1)
	var fresh := _spawn(&"swordsman", Vector2(830, 470), 1)
	line.target_squad_id = broken.id
	broken.routed = true
	assert_eq(_pick(line), fresh.id)


func test_shock_cavalry_rides_clear_and_charges_again() -> void:
	var knights := _spawn(&"gendarme", Vector2(800, 450), 0)
	var foe := _spawn(&"swordsman", Vector2(1100, 450), 1)
	foe.stance = SimSquad.Stance.HOLD_GROUND
	knights.issue(SquadOrder.new(SimSquad.Order.ATTACK, foe.anchor, Vector2.RIGHT, foe.id), false)
	var charges := 0
	var rode_out := false
	for i in SimWorld.TICK_RATE * 30:
		_world.step()
		for event in _world.events:
			charges += int(event.type == SimEvent.Type.CHARGE and event.source_team == 0)
		rode_out = rode_out or knights.recharge_until > _world.tick
		if not foe.is_alive() or not knights.is_alive():
			break
	assert_true(rode_out, "the knights pulled out of the melee")
	assert_true(charges >= 2, "and charged again (%d charges)" % charges)


func test_cavalry_does_not_cycle_into_pikes() -> void:
	var knights := _spawn(&"gendarme", Vector2(800, 450), 0)
	var pikes := _spawn(&"pikeman", Vector2(860, 450), 1)
	knights.melee_ticks = _db.rules.tactics.recharge_after_ticks + 5
	knights.members[0].engaged_ticks = 10
	_retarget_tick(knights)
	SquadAI.update(_world, knights)
	assert_true(knights.recharge_until <= _world.tick)
	assert_eq(knights.target_squad_id, pikes.id)


func test_a_holding_line_guards_its_archers() -> void:
	var line := _spawn(&"swordsman", Vector2(600, 450), 0)
	line.stance = SimSquad.Stance.DEFENSIVE
	_spawn(&"archer", Vector2(600, 650), 0)
	var raiders := _spawn(&"scout_rider", Vector2(720, 770), 1)  # 340 px from the line
	assert_eq(_pick(line), -1, "too far from the line and from the archers")
	raiders.anchor = Vector2(690, 680)  # 247 from the line, 95 from the archers
	assert_eq(_pick(line), raiders.id, "falling on the archers")


func test_a_line_without_shooters_keeps_its_short_reach() -> void:
	var line := _spawn(&"swordsman", Vector2(600, 450), 0)
	line.stance = SimSquad.Stance.DEFENSIVE
	_spawn(&"scout_rider", Vector2(820, 450), 1)
	assert_eq(_pick(line), -1)


func test_wild_troops_do_not_wait_for_stragglers() -> void:
	var orcs := _spawn(&"orc_raider", Vector2(600, 300), 0)
	var line := _spawn(&"swordsman", Vector2(600, 600), 0)
	for squad: SimSquad in [orcs, line]:
		for straggler in 2:  # far behind: the squad (of seven or eight, 0.17.0) scatters
			squad.members[straggler].pos += Vector2(-400, 0)
		squad.issue(
			SquadOrder.new(SimSquad.Order.MOVE, squad.anchor + Vector2(600, 0), Vector2.RIGHT),
			false
		)
	var orcs_from := orcs.anchor
	var line_from := line.anchor
	SquadAI.update(_world, orcs)
	SquadAI.update(_world, line)
	assert_true(orcs.anchor.x > orcs_from.x, "the orcs run on")
	assert_eq(line.anchor, line_from, "the swordsmen wait for their man")


func test_a_fallen_leader_shakes_his_side_and_heartens_the_enemy() -> void:
	var hero := _spawn(&"captain", Vector2(600, 450), 0)
	var near := _spawn(&"swordsman", Vector2(650, 500), 0)
	var far := _spawn(&"swordsman", Vector2(1500, 450), 0)
	var veteran := _spawn(&"swordsman", Vector2(560, 380), 0)
	veteran.veteran_grade = 3
	var foe := _spawn(&"militia", Vector2(700, 450), 1)
	foe.shock = 30
	Combat.apply_damage(_world, hero.members[0], 9999, Vector2(700, 450))
	BattleMorale.leader_losses(_world)
	var shock := _db.rules.tactics.leader_loss_shock
	assert_eq(near.shock, shock)
	assert_eq(far.shock, 0, "out of range")
	assert_true(veteran.shock > 0 and veteran.shock < shock, "veterans hold better")
	assert_eq(foe.shock, 30 - _db.rules.tactics.leader_kill_relief)


func _spawn(kind: StringName, point: Vector2, team: int) -> SimSquad:
	var squad := _world.spawn_squad(kind, team, point, Vector2.RIGHT if team == 0 else Vector2.LEFT)
	squad.stance = SimSquad.Stance.AGGRESSIVE
	return squad


## Moves the clock on to a tick on which [param squad] looks for a new enemy, and calls it to
## decide then (squads decide every few ticks: SimSchedule).
func _retarget_tick(squad: SimSquad) -> void:
	var tick := SquadAI.RETARGET_PERIOD * 10 - squad.retarget_phase
	while tick <= _world.tick:
		tick += SquadAI.RETARGET_PERIOD
	_world.tick = tick
	squad.think_now = true


## The enemy squad [param squad] picks right now (-1: none).
func _pick(squad: SimSquad) -> int:
	_retarget_tick(squad)
	SquadAI.update(_world, squad)
	return squad.target_squad_id


func test_guard_range_remains_exact_across_squad_grid_cells() -> void:
	var line := _spawn(&"swordsman", Vector2(600, 450), 0)
	line.stance = SimSquad.Stance.DEFENSIVE
	var reach := _world.db.rules.tactics.guard_reach
	var archer := _spawn(&"archer", line.anchor + Vector2(reach, 0), 0)
	var enemy := _spawn(&"scout_rider", line.anchor + Vector2(reach - 10, 0), 1)
	assert_eq(_pick(line), enemy.id, "ally exactly on the guard boundary is protected")
	archer.anchor.x += 2.0
	assert_eq(_pick(line), -1, "an ally just outside guard reach does not extend targeting")
