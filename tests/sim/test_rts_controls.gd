extends TestCase
## Stage 3 orders and settings in an actual simulation, with no UI dependency.

const FIELD := Rect2(0, 0, 1800, 800)

var _db: GameDB
var _world: SimWorld


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_world = SimWorld.new(_db, 1, FIELD)


func test_commands_round_trip_and_reject_invalid_arguments() -> void:
	var squad := _spawn(&"pikeman", Vector2(120, 350))
	var enemy := _spawn(&"militia", Vector2(800, 350), 1)
	var ids := PackedInt32Array([squad.id])
	var point := Vector2(440, 280)
	var commands: Array[SimCommand] = [
		MoveCommand.create(1, ids, point, FormationPlan.Arrangement.SQUARE, true),
		FormLineCommand.create(2, ids, point, point + Vector2.DOWN * 120, true),
		AttackCommand.create(3, ids, enemy.id, true),
		AttackMoveCommand.create(4, ids, point, FormationPlan.Arrangement.COLUMN, true),
		RetreatCommand.create(5, ids, point, FormationPlan.Arrangement.LINE, true),
		SortieCommand.from_rally(
			5, ids, Vector2(220, 220), point, FormationPlan.Arrangement.LINE, true
		),
		SetFormationCommand.create(6, ids, FormationDef.Kind.LOOSE),
		SetStanceCommand.create(7, ids, SimSquad.Stance.HOLD_GROUND),
		SetFireModeCommand.create(8, ids, SimSquad.FireMode.VOLLEY),
	]
	var bad_commands: Array[SimCommand] = [
		MoveCommand.create(1, ids, point, FormationPlan.Arrangement.WEDGE),
		FormLineCommand.create(2, ids, point, point),
		AttackCommand.create(3, ids, squad.id),
		AttackMoveCommand.create(4, ids, Vector2.INF),
		RetreatCommand.create(5, [], point),
		SortieCommand.from_rally(5, ids, Vector2.INF, point, FormationPlan.Arrangement.LINE, true),
		SetFormationCommand.create(6, ids, 99 as FormationDef.Kind),
		SetStanceCommand.create(7, ids, 99 as SimSquad.Stance),
		SetFireModeCommand.create(8, ids, 99 as SimSquad.FireMode),
	]
	for command in commands:
		var raw: Dictionary = JSON.parse_string(JSON.stringify(command.to_dict()))
		var decoded := SimCommand.from_dict(raw)
		assert_true(decoded != null, command.get_kind())
		if decoded != null:
			assert_eq(decoded.to_dict(), command.to_dict(), command.get_kind())
			assert_eq(decoded.validate(_world), "", command.get_kind())
	for command in bad_commands:
		assert_false(command.validate(_world).is_empty(), command.get_kind())
	var malformed := SimCommand.from_dict({"type": "move", "point": [12], "squad_ids": [squad.id]})
	assert_false(malformed.validate(_world).is_empty(), "incomplete replay vector")
	var legacy := (
		SimCommand.from_dict(
			{"type": "move", "tick": 1, "squad_ids": [squad.id], "point": [400, 250]}
		)
		as MoveCommand
	)
	assert_eq(legacy.arrangement, FormationPlan.Arrangement.LINE, "legacy move arrangement")
	assert_false(legacy.queued)


func test_dragged_line_preserves_order_width_and_facing() -> void:
	var first := _spawn(&"pikeman", Vector2(140, 140))
	var second := _spawn(&"arquebusier", Vector2(140, 265))
	var third := _spawn(&"gendarme", Vector2(140, 400))
	var ids := PackedInt32Array([third.id, first.id, second.id])
	var start := Vector2(470, 80)
	var end := Vector2(470, 590)
	FormLineCommand.create(1, ids, end, start).apply(_world)
	var width := first.width() + second.width() + third.width()
	var scale := (start.distance_to(end) - 2.0 * FormationPlan.GAP) / width
	assert_near(first.order_point.x, 470.0)
	assert_near(second.order_point.x, 470.0)
	assert_near(third.order_point.x, 470.0)
	assert_near(first.order_point.y - first.width() * scale * 0.5, start.y)
	assert_near(third.order_point.y + third.width() * scale * 0.5, end.y)
	var gap := second.order_point.y - first.order_point.y
	assert_near(gap, (first.width() + second.width()) * scale * 0.5 + FormationPlan.GAP)
	assert_true(first.order_facing.is_equal_approx(Vector2.RIGHT))
	assert_true(gap > (first.width() + second.width()) * 0.5)
	for tick in 700:
		_world.step()
	assert_true(first.anchor.is_equal_approx(first.order_point))
	assert_true(third.anchor.is_equal_approx(third.order_point))
	assert_empty(_world.validate())


func test_square_faces_out_and_column_follows_travel_direction() -> void:
	var ids := PackedInt32Array()
	for index in 4:
		ids.append(_spawn(&"pikeman", Vector2(140, 120 + 125 * index)).id)
	var center := Vector2(500, 360)
	var square := FormationPlan.move(_world, ids, center, FormationPlan.Arrangement.SQUARE, false)
	var facings: Dictionary[Vector2, bool] = {}
	for placement in square:
		var direction := (placement.point - center).normalized()
		assert_true(direction.dot(placement.facing) > 0.99)
		facings[placement.facing.snapped(Vector2.ONE)] = true
	assert_eq(facings.size(), 4)
	var origin := FormationPlan.center_of(FormationPlan.collect(_world, ids))
	var direction := (center - origin).normalized()
	var column := FormationPlan.move(_world, ids, center, FormationPlan.Arrangement.COLUMN, false)
	assert_eq(column.size(), 4)
	for index in range(1, column.size()):
		var offset := (column[index - 1].point - column[index].point).normalized()
		assert_true(offset.dot(direction) > 0.99)
		assert_true(column[index].facing.is_equal_approx(direction))


func test_drawn_line_can_turn_a_squad_in_place() -> void:
	var squad := _spawn(&"gendarme", Vector2(430, 360))
	var top := squad.anchor - Vector2.DOWN * 100
	var bottom := squad.anchor + Vector2.DOWN * 100
	var orders := FormLineCommand.create(1, [squad.id], bottom, top)
	orders.apply(_world)
	assert_eq(squad.order_point, squad.anchor)
	_world.step()
	assert_true(squad.facing.angle_to(Vector2.LEFT) != 0.0, "a formation wheels, not snaps")
	for tick in SimWorld.TICK_RATE:
		_world.step()
	assert_eq(squad.facing, Vector2.LEFT, "finished the turn after the order ended")
	assert_empty(_world.validate())


func test_cavalry_wedge_has_a_forward_point() -> void:
	var front := _spawn(&"gendarme", Vector2(150, 350))
	var flank_a := _spawn(&"gendarme", Vector2(150, 270))
	var flank_b := _spawn(&"scout_rider", Vector2(150, 430))
	var ids := PackedInt32Array([flank_b.id, flank_a.id, front.id])
	var command := MoveCommand.create(1, ids, Vector2(580, 350), FormationPlan.Arrangement.WEDGE)
	assert_eq(command.validate(_world), "")
	command.apply(_world)
	assert_true(front.order_point.x > flank_a.order_point.x)
	assert_true(front.order_point.x > flank_b.order_point.x)
	assert_true(front.order_point.y > flank_a.order_point.y)
	assert_true(front.order_point.y < flank_b.order_point.y)


func test_loose_formation_scales_slots_immediately() -> void:
	var squad := _spawn(&"pikeman", Vector2(300, 350))
	var spacing := squad.spacing()
	SetFormationCommand.create(1, [squad.id], FormationDef.Kind.LOOSE).apply(_world)
	assert_near(squad.spacing(), spacing * 1.8)
	assert_near(squad.slot_position(0).distance_to(squad.slot_position(1)), spacing * 1.8)
	assert_empty(_world.validate())


func test_hold_ground_keeps_anchor_and_aggressive_pursues() -> void:
	var stationary := _spawn(&"pikeman", Vector2(250, 230))
	var aggressive := _spawn(&"pikeman", Vector2(250, 600))
	var near := _spawn(&"militia", Vector2(298, 230), 1)
	var far := _spawn(&"militia", Vector2(520, 600), 1)
	near.stance = SimSquad.Stance.HOLD_GROUND
	far.stance = SimSquad.Stance.HOLD_GROUND
	var original := stationary.anchor
	_world.queue_command(SetStanceCommand.create(1, [stationary.id], SimSquad.Stance.HOLD_GROUND))
	_world.queue_command(SetStanceCommand.create(1, [aggressive.id], SimSquad.Stance.AGGRESSIVE))
	var swung := false
	for tick in 135:
		_world.step()
		for event in _world.events:
			if (
				event.type == SimEvent.Type.SWING
				and _world.get_unit(event.source_id) in stationary.members
			):
				swung = true
	assert_eq(stationary.anchor, original)
	assert_true(swung, "hold ground still attacks within reach")
	assert_true(aggressive.anchor.x > original.x + 60.0)


func test_volley_waits_for_every_shooter_and_hold_fire_stops_shots() -> void:
	var shooters := _spawn(&"arquebusier", Vector2(300, 360))
	var target := _spawn(&"swordsman", Vector2(515, 360), 1)
	target.stance = SimSquad.Stance.HOLD_GROUND
	shooters.members[0].cooldown_ticks = 0
	shooters.members[1].cooldown_ticks = 6
	shooters.members[2].cooldown_ticks = 14
	_world.queue_command(SetFireModeCommand.create(1, [shooters.id], SimSquad.FireMode.VOLLEY))
	for tick in 13:
		_world.step()
		assert_eq(_fire_count(), 0)
	_world.step()
	assert_eq(_fire_count(), shooters.members.size(), "all shooters fire in one tick")
	_world.queue_command(SetFireModeCommand.create(15, [shooters.id], SimSquad.FireMode.HOLD_FIRE))
	for tick in 100:
		_world.step()
		assert_eq(_fire_count(), 0)


## A volley used to be fire at will, only slower. Now its crash shakes the target squad.
func test_a_volley_shocks_the_target_and_fire_at_will_does_not() -> void:
	var rules := _db.rules.combat
	for mode: SimSquad.FireMode in [SimSquad.FireMode.AT_WILL, SimSquad.FireMode.VOLLEY]:
		_world = SimWorld.new(_db, 1, FIELD)
		_world.morale = BattleMorale.new()
		var shooters := _spawn(&"arquebusier", Vector2(300, 360))
		var target := _spawn(&"swordsman", Vector2(515, 360), 1)
		target.stance = SimSquad.Stance.HOLD_GROUND
		shooters.fire_mode = mode
		var fired := 0
		for tick in 40:
			_world.step()
			fired = _fire_count()
			if fired > 0:
				break
		assert_true(fired > 0, "the shooters fire")
		var expected := rules.volley_shock if mode == SimSquad.FireMode.VOLLEY else 0
		assert_eq(target.shock, expected, "shock right after the first shots")
		if mode == SimSquad.FireMode.VOLLEY:
			target.shock = rules.volley_shock_cap - 1
			UnitAI.fire_volley(_world, shooters)
			for member in shooters.members:
				member.cooldown_ticks = 0
			UnitAI.fire_volley(_world, shooters)
			assert_eq(target.shock, rules.volley_shock_cap, "capped")


func test_attack_fixes_target_then_retreat_ignores_nearby_enemies() -> void:
	var squad := _spawn(&"swordsman", Vector2(350, 300))
	var decoy := _spawn(&"militia", Vector2(405, 300), 1)
	var target := _spawn(&"militia", Vector2(555, 300), 1)
	decoy.stance = SimSquad.Stance.HOLD_GROUND
	target.stance = SimSquad.Stance.HOLD_GROUND
	_world.queue_command(AttackCommand.create(1, [squad.id], target.id))
	_world.queue_command(
		RetreatCommand.create(
			2, [squad.id], Vector2(210, 300), FormationPlan.Arrangement.LINE, true
		)
	)
	for tick in 8:
		_world.step()
		assert_eq(squad.target_squad_id, target.id)
	for member in squad.members:
		var victim := _world.get_unit(member.target_id)
		assert_true(victim != null and victim.squad_id == target.id)
	for member in target.members:
		Combat.apply_damage(_world, member, member.hp, Vector2.ZERO)
	for tick in 3:
		_world.step()
	assert_eq(squad.order, SimSquad.Order.RETREAT)
	var position := squad.anchor
	for tick in 20:
		_world.step()
		for event in _world.events:
			assert_false(event.type == SimEvent.Type.SWING and event.source_team == 0)
	assert_true(squad.anchor.x < position.x)


func test_attack_move_engages_on_the_way_and_resumes() -> void:
	var squad := _spawn(&"swordsman", Vector2(150, 420))
	var enemy := _spawn(&"militia", Vector2(350, 420), 1)
	enemy.stance = SimSquad.Stance.HOLD_GROUND
	var destination := Vector2(630, 420)
	_world.queue_command(AttackMoveCommand.create(1, [squad.id], destination))
	var engaged := false
	for tick in 300:
		_world.step()
		if squad.mode == SimSquad.Mode.ENGAGE and squad.target_squad_id == enemy.id:
			engaged = true
			break
	assert_true(engaged)
	for member in enemy.members:
		Combat.apply_damage(_world, member, member.hp, Vector2.ZERO)
	# Walking pace comes from units.csv: wait for the arrival, with a generous bound.
	for tick in 1000:
		_world.step()
		if squad.anchor.is_equal_approx(destination):
			break
	assert_true(squad.anchor.is_equal_approx(destination), "continued to the destination")


func test_shift_queues_legs_and_plain_order_replaces_queue() -> void:
	var squad := _spawn(&"gendarme", Vector2(180, 500))
	var first := Vector2(300, 500)
	var second := Vector2(440, 500)
	_world.queue_command(MoveCommand.create(1, [squad.id], first))
	_world.queue_command(
		MoveCommand.create(1, [squad.id], second, FormationPlan.Arrangement.LINE, true)
	)
	_world.step()
	assert_eq(squad.order_point, first)
	assert_eq(squad.order_queue.size(), 1)
	assert_eq(squad.order_queue[0].point, second)
	var reached_first := false
	for tick in 160:
		_world.step()
		reached_first = reached_first or squad.anchor.is_equal_approx(first)
	assert_true(reached_first)
	assert_true(squad.anchor.is_equal_approx(second))
	var now := _world.tick + 1
	_world.queue_command(MoveCommand.create(now, [squad.id], first))
	_world.queue_command(
		MoveCommand.create(now, [squad.id], second, FormationPlan.Arrangement.LINE, true)
	)
	_world.queue_command(MoveCommand.create(now, [squad.id], Vector2(520, 500)))
	_world.step()
	assert_eq(squad.order_point, Vector2(520, 500))
	assert_true(squad.order_queue.is_empty())


func test_turtle_softens_projectiles_for_shield_squads_only() -> void:
	var shield := _spawn(&"rondashier", Vector2(445, 285))
	var bow := _spawn(&"archer", Vector2(180, 285), 1)
	var unit := shield.members[0]
	var turtle := SetFormationCommand.create(1, [shield.id], FormationDef.Kind.TURTLE)
	assert_eq(turtle.validate(_world), "")
	turtle.apply(_world)
	assert_near(shield.speed_factor, 0.65)
	assert_false(
		(
			SetFormationCommand
			. create(1, [bow.id], FormationDef.Kind.TURTLE)
			. validate(_world)
			. is_empty()
		)
	)
	var arrow := _world.projectiles.acquire()
	arrow.setup(1, bow.members[0], unit.pos, 0, 1)
	_world.tick = 1
	var query: Array[SimUnit] = []
	Combat.resolve_impacts(_world, query)
	# The shield's arrow ward (0.15.0) first, then the turtle's cover.
	var exact := (
		CombatRules.compute_damage(bow.def, shield.def) * _db.rules.combat.arrow_ward_factor
	)
	var low := unit.def.max_hp - maxi(1, roundi(maxi(1, floori(exact)) * 0.55))
	var high := unit.def.max_hp - maxi(1, roundi(ceili(exact) * 0.55))
	assert_true(unit.hp == low or unit.hp == high, "hp %d" % unit.hp)


func test_sortie_musters_before_the_attack_move() -> void:
	var squad := _spawn(&"gendarme", Vector2(250, 450))
	var rally := Vector2(150, 400)
	var destination := Vector2(530, 490)
	(
		SortieCommand
		. from_rally(1, [squad.id], rally, destination, FormationPlan.Arrangement.LINE, false)
		. apply(_world)
	)
	assert_eq(squad.order, SimSquad.Order.RETREAT)
	assert_eq(squad.order_point, rally)
	assert_eq(squad.order_queue.size(), 1)
	assert_eq(squad.order_queue[0].kind, SimSquad.Order.ATTACK_MOVE)
	assert_eq(squad.order_queue[0].point, destination)


func _spawn(unit_type: StringName, anchor: Vector2, team: int = 0) -> SimSquad:
	return _world.spawn_squad(unit_type, team, anchor, Vector2.RIGHT if team == 0 else Vector2.LEFT)


func _fire_count() -> int:
	var count := 0
	for event in _world.events:
		if event.type == SimEvent.Type.FIRE and event.source_team == 0:
			count += 1
	return count


func test_oversized_front_uses_a_second_row_without_overlapping_anchors() -> void:
	var ids := PackedInt32Array()
	for index in 10:  # ten squads of seven pikes (0.17.0) need about 1250 px abreast
		ids.append(_spawn(&"pikeman", Vector2(120, 40 + index * 70)).id)
	var plan := FormationPlan.drawn_line(_world, ids, Vector2(400, 0), Vector2(400, 800), false)
	var rows: Dictionary[float, bool] = {}
	assert_eq(plan.size(), 10)
	for index in plan.size():
		var current := plan[index]
		rows[current.point.x] = true
		assert_true(FIELD.grow(0.1).has_point(current.point))
		for prior in range(index):
			var other := plan[prior]
			if other.point.x == current.point.x:
				assert_true(other.point.distance_to(current.point) >= current.squad.width())
	assert_eq(rows.size(), 2)


func test_drag_changes_actual_files_and_preview_slots_keep_their_distances() -> void:
	var squad := _world.spawn_squad(&"archer", 0, Vector2(450.0, 320.0), Vector2.RIGHT)
	var ids := PackedInt32Array([squad.id])
	var start := Vector2(750.0, 295.0)
	var end := Vector2(750.0, 345.0)
	var narrow := FormationPlan.drawn_line(_world, ids, start, end, false, true)[0]
	assert_true(narrow.files < squad.members.size())
	var spread := (
		FormationPlan.drawn_line(_world, ids, start, end + Vector2.DOWN * 260.0, false, true)[0]
	)
	assert_eq(spread.files, squad.members.size())
	for a in squad.members.size():
		for b in range(a):
			assert_true(narrow.slot(a).distance_to(narrow.slot(b)) >= squad.def.radius * 2.0)
	var first := FormLineCommand.create(1, ids, start, end, false, true)
	var copy := SimCommand.from_dict(first.to_dict()) as FormLineCommand
	copy.apply(_world)
	assert_eq(squad.files(), narrow.files)


func test_resized_line_budgets_gaps_before_wrapping_mixed_squads() -> void:
	var archers := _spawn(&"archer", Vector2(350, 320))
	var infantry := _spawn(&"swordsman", Vector2(350, 480))
	var ids := PackedInt32Array([archers.id, infantry.id])
	var plan := FormationPlan.drawn_line(
		_world, ids, Vector2(650, 342), Vector2(650, 458), false, true
	)
	assert_eq(plan.size(), 2)
	if plan.size() != 2:
		return
	assert_near(plan[0].point.x, plan[1].point.x, 0.01, "both squads fit on the front")
	for a in archers.members.size():
		for b in infantry.members.size():
			var gap := plan[0].slot(a).distance_to(plan[1].slot(b))
			assert_true(gap >= archers.def.radius + infantry.def.radius)


func test_resized_line_preserves_footprint_at_edges_or_refuses_it_atomically() -> void:
	var squad := _spawn(&"archer", Vector2(150, 130))
	var ids := PackedInt32Array([squad.id])
	var edge := _world.bounds.end
	var plan := FormationPlan.drawn_line(
		_world, ids, edge - Vector2(94, 94), edge + Vector2(16, 16), false, true
	)
	assert_eq(plan.size(), 1)
	if plan.size() == 1:
		var inner := _world.bounds.grow(-squad.def.radius - 0.01)
		for member in squad.members:
			var slot := plan[0].slot(member.slot_index)
			assert_true(inner.grow(0.02).has_point(slot), "body fits the world edge")
	var small := SimWorld.new(_db, 8, Rect2(0, 0, 120, 100))
	var packed: PackedInt32Array = []
	for i in 8:
		var group := small.spawn_squad(&"swordsman", 0, Vector2(50, 50), Vector2.RIGHT)
		packed.append(group.id)
	var impossible := FormLineCommand.create(
		1, packed, Vector2(60, 40), Vector2(60, 62), false, true
	)
	assert_true(
		(
			FormationPlan
			. drawn_line(small, packed, impossible.start, impossible.end, false, true)
			. is_empty()
		),
		"do not compress a formation that cannot fit"
	)
	impossible.apply(small)
	for id in packed:
		assert_eq(small.get_squad(id).order, SimSquad.Order.NONE)
