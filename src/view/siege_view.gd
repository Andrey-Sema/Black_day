class_name SiegeView
extends RefCounted
## Read-only silhouettes and threat markers for the siege sandbox.

const WALL_COLORS: Array[Color] = [
	Color("a7a295"), Color("91867b"), Color("ba7770"), Color("746258")
]
const DAMAGE_BAR := Color("edba66")


static func terrain(canvas: Node2D, siege: SiegeBattle, tick: int) -> void:
	var wall := siege.fortress
	for trap: SiegeTrap in siege.traps.values():
		_trap(canvas, trap, tick)
	for section in wall.segments:
		_wall(canvas, siege, section, tick)
	_powder(canvas, siege, tick)
	var keep := BattleSpace.project(Vector2(siege.objective_x, wall.bounds.get_center().y))
	canvas.draw_line(keep - Vector2(0, 120), keep + Vector2(0, 120), Color("709ba7"), 3.0)
	_label(canvas, keep + Vector2(-22, -132), "KEEP", Color("c0dce7"), 15)
	for machine in siege.machines:
		_machine(canvas, siege, machine, tick)


static func projectiles(canvas: Node2D, siege: SiegeBattle, time: float) -> void:
	for shot in siege.shots:
		var progress := shot.progress(time)
		var ground := shot.origin.lerp(shot.point, progress)
		var peak := 125.0 if shot.lob else 14.0
		var elevation := 4.0 * progress * (1.0 - progress) * peak
		if shot.team == 0 and shot.kind != SiegeShot.Target.RICOCHET:
			elevation += (1.0 - progress) * shot.elevation
		var p := BattleSpace.project(ground, elevation)
		var color := Color("ffc479") if shot.team == 0 else Color("f18c65")
		canvas.draw_circle(p, 5.0 if shot.lob or shot.bounces else 3.0, color)
		if shot.kind == SiegeShot.Target.RICOCHET:
			canvas.draw_line(BattleSpace.project(shot.origin), p, color, 3.0)


static func pick_machine(siege: SiegeBattle, point: Vector2) -> int:
	var id := -1
	var distance := 26.0 * 26.0
	for machine in siege.machines:
		if machine.active():
			var actual := _machine_position(machine)
			var square := point.distance_squared_to(actual)
			if square < distance:
				id = machine.id
				distance = square
	return id


static func pick_wall(siege: SiegeBattle, point: Vector2) -> int:
	var wall := siege.fortress
	if absf(point.x - wall.x) > wall.half_width + 8.0:
		return -1
	var projected := point + Vector2(0.0, wall.height * BattleSpace.HEIGHT)
	var world_y := projected.y / BattleSpace.DEPTH
	if world_y < wall.bounds.position.y or world_y > wall.bounds.end.y:
		return -1
	var section := wall.section_at(world_y)
	return section.index if section.hp > 0 and not (section.gate and section.passable()) else -1


static func _wall(canvas: Node2D, siege: SiegeBattle, section: SiegeSegment, tick: int) -> void:
	var wall := siege.fortress
	var center := BattleSpace.project(wall.center(section), wall.height)
	var rect := Rect2(
		wall.x - wall.half_width,
		section.band.x,
		wall.half_width * 2.0,
		section.band.y - section.band.x
	)
	var ground := BattleSpace.PROJECTION * rect
	var top := ground
	top.position.y -= wall.height * BattleSpace.HEIGHT
	if section.passable():
		var color := Color("786752") if section.hp == 0 else Color("9c835c")
		canvas.draw_rect(ground, color.darkened(0.2))
		canvas.draw_rect(ground.grow(-3), color, false, 2.0)
		_label(
			canvas,
			ground.get_center() + Vector2(-23, 5),
			"BREACH" if section.hp == 0 else "OPEN",
			Color("f1dcac"),
			13
		)
		if section.hp == 0:
			return
		if section.gate:
			canvas.draw_rect(top.grow(-2), Color("8e8578"))
			var gate_tower: SiegeTower = siege.towers.get(section.index)
			if gate_tower != null and gate_tower.hp > 0:
				_tower(canvas, siege, gate_tower, center, tick)
			return
	var shade := WALL_COLORS[section.state()]
	if section.captured:
		shade = shade.lerp(Color("af4041"), 0.6)
	canvas.draw_rect(
		Rect2(top.position, top.size + Vector2(0, wall.height * BattleSpace.HEIGHT)),
		shade.darkened(0.4)
	)
	canvas.draw_rect(top.grow(-1), shade)
	canvas.draw_rect(top.grow(-2), shade.lightened(0.25), false, 2.0)
	if section.gate:
		_gate(canvas, center, section, wall.half_width)
	else:
		for offset: float in [-22.0, 0.0, 22.0]:
			canvas.draw_rect(
				Rect2(center + Vector2(offset - 5.0, -top.size.y * 0.5), Vector2(10, 7)),
				shade.lightened(0.4)
			)
	_label(canvas, center + Vector2(-7, -18), str(section.index + 1), Color("f6efdc"), 14)
	_bar(canvas, center + Vector2(-21, -12), 42, float(section.hp) / section.max_hp)
	var tower: SiegeTower = siege.towers.get(section.index)
	if tower != null and tower.hp > 0:
		_tower(canvas, siege, tower, center, tick)
	if section.heat_until > tick:
		_flame(canvas, ground.get_center(), tick)


static func _gate(canvas: Node2D, center: Vector2, section: SiegeSegment, width: float) -> void:
	var color := Color("735840") if not section.leaves_open else Color("4e514c")
	var box := Rect2(center + Vector2(-width + 5, 0), Vector2(width * 2.0 - 10, 24))
	canvas.draw_rect(box, color)
	if not section.grate_raised:
		for i in 6:
			var x := box.position.x + float(i) * box.size.x / 6.0
			canvas.draw_line(
				Vector2(x, box.position.y), Vector2(x, box.end.y), Color("c1bfb5"), 3.0
			)


static func _tower(
	canvas: Node2D, siege: SiegeBattle, tower: SiegeTower, center: Vector2, tick: int
) -> void:
	var point := center + Vector2(0, -36)
	var color := (
		Color("5c8693") if not siege.fortress.segments[tower.section].captured else Color("8e6260")
	)
	canvas.draw_rect(Rect2(point - Vector2(17, 13), Vector2(34, 25)), color)
	_label(canvas, point + Vector2(-10, 5), "L%d" % tower.level, Color.WHITE, 14)
	_bar(canvas, point + Vector2(-18, -17), 36, float(tower.hp) / tower.max_hp(siege.catalog))
	if tower.heat_until > tick:
		_flame(canvas, point, tick)


static func _machine_position(machine: SiegeMachine) -> Vector2:
	return BattleSpace.project(machine.pos) - Vector2(0, 10)


static func _machine(canvas: Node2D, siege: SiegeBattle, machine: SiegeMachine, tick: int) -> void:
	var point := _machine_position(machine)
	if not machine.active():
		canvas.draw_circle(point, 7, Color("4f4739"))
		return
	if machine.profile.mode == &"access":
		_ladder(canvas, siege, machine, point)
	else:
		_silhouette(canvas, machine, point)
	var name_pos := point + Vector2(-26, -22 - float(machine.id % 3) * 12.0)
	_label(canvas, name_pos + Vector2(1, 2), machine.profile.title, Color("27231d"), 20)
	_label(canvas, name_pos, machine.profile.title, Color("fff0d4"), 20)
	_bar(canvas, point + Vector2(-15, 12), 30, float(machine.hp) / machine.profile.hp)
	if machine.state == SiegeMachine.State.WORK and machine.profile.mode == &"dig":
		_dust(canvas, point, tick, machine.id)
	if machine.heat_until > tick:
		_flame(canvas, point, tick)
	if machine.marked_until > tick:
		canvas.draw_arc(point, 19, 0, TAU, 20, Color("ffd773"), 2.0)


static func _silhouette(canvas: Node2D, machine: SiegeMachine, point: Vector2) -> void:
	var wood := Color("b78361")
	var iron := Color("96928a")
	var shade := Color("38322e")
	var mode := machine.profile.mode
	match mode:
		&"dig":
			canvas.draw_circle(point, 8, wood)
			canvas.draw_line(point + Vector2(-12, -7), point + Vector2(10, 7), iron, 4)
		&"blast", &"gate_blast":
			canvas.draw_circle(point, 10, Color("ab6645"))
			canvas.draw_arc(point, 10, 0, TAU, 16, shade, 2)
			canvas.draw_circle(point + Vector2(5, -8), 3, Color("ffcf77"))
		_:
			canvas.draw_rect(Rect2(point - Vector2(16, 6), Vector2(32, 12)), wood.darkened(0.35))
			for x: float in [-11.0, 11.0]:
				canvas.draw_circle(point + Vector2(x, 6), 5, shade)
	match mode:
		&"ram":
			canvas.draw_rect(Rect2(point - Vector2(16, 16), Vector2(32, 10)), wood)
			canvas.draw_line(
				point - Vector2(24, 1), point + Vector2(12, -1), wood.lightened(0.2), 5
			)
		&"lob":
			canvas.draw_line(
				point + Vector2(-14, -22), point + Vector2(9, 2), wood.lightened(0.3), 5
			)
			canvas.draw_circle(point + Vector2(-14, -22), 5, iron)
		&"bolt":
			canvas.draw_line(
				point - Vector2(23, 7), point + Vector2(12, -6), wood.lightened(0.3), 5
			)
			canvas.draw_arc(point + Vector2(-5, -9), 9, -PI * 0.5, PI * 0.5, 12, iron, 3)
		&"ball":
			canvas.draw_line(point - Vector2(23, 10), point + Vector2(9, -4), iron, 9)


static func _ladder(
	canvas: Node2D, siege: SiegeBattle, machine: SiegeMachine, point: Vector2
) -> void:
	var top := point + Vector2(-20, -17)
	var active := machine.state == SiegeMachine.State.ACCESS
	if active:
		var section := siege.fortress.segments[machine.target_section]
		top = BattleSpace.project(siege.fortress.center(section), siege.fortress.height)
	var color := Color("c28d5a")
	var width := 10.0 if machine.profile.id == &"ladder" else 18.0
	var side := Vector2(0, width)
	canvas.draw_line(point, top, color, 4.0)
	canvas.draw_line(point + side, top + side, color, 4.0)
	for i in 5:
		var rung := point.lerp(top, float(i) / 5.0)
		canvas.draw_line(rung, rung + side, color.lightened(0.15), 3.0)


static func _trap(canvas: Node2D, trap: SiegeTrap, tick: int) -> void:
	var point := BattleSpace.project(trap.position)
	var color := Color("662e22")
	match trap.profile.mode:
		&"moat":
			color = Color("467a86")
		&"tar":
			color = Color("3e332d")
		&"stakes", &"caltrops":
			color = Color("8f7645")
	if trap.spent:
		color = Color("574940")
	canvas.draw_set_transform(point, 0.0, Vector2(1.0, BattleSpace.DEPTH))
	canvas.draw_circle(Vector2.ZERO, trap.profile.reach, color)
	canvas.draw_set_transform(Vector2.ZERO)
	if trap.profile.mode != &"mine" or trap.spent:
		_label(
			canvas,
			point + Vector2(-15, 4),
			trap.profile.title if not trap.spent else "Spent",
			Color("e5dec2"),
			14
		)
	if trap.heat_until > tick:
		_flame(canvas, point, tick)


static func _powder(canvas: Node2D, siege: SiegeBattle, tick: int) -> void:
	var point := BattleSpace.project(siege.powder_position)
	canvas.draw_rect(
		Rect2(point - Vector2(12, 10), Vector2(24, 20)),
		Color("80684d") if siege.powder_hp > 0 else Color("302b24")
	)
	_label(canvas, point + Vector2(-20, -16), "Powder", Color("e9d3a6"), 14)
	if siege.powder_heat > tick and siege.powder_hp > 0:
		_flame(canvas, point, tick)


static func _flame(canvas: Node2D, point: Vector2, tick: int) -> void:
	var wave := sin(float(tick) * 0.43)
	canvas.draw_circle(point + Vector2(0, -5), 12.0 + wave * 3.0, Color(1, 0.38, 0.09, 0.63))
	canvas.draw_circle(point + Vector2(2, -7), 6.0 + wave * 1.5, Color("ffcc64"))


static func _dust(canvas: Node2D, point: Vector2, tick: int, phase: int) -> void:
	for i in 4:
		var radius := 4.0 + float(i)
		var wave := sin(float(tick + phase + i * 9) * 0.27)
		canvas.draw_circle(
			point + Vector2(wave * 10.0, -float(i) * 5.0), radius, Color(0.9, 0.72, 0.48, 0.43)
		)


static func _bar(canvas: Node2D, point: Vector2, width: float, hp: float) -> void:
	canvas.draw_rect(Rect2(point, Vector2(width, 3)), Color("352e28"))
	canvas.draw_rect(Rect2(point, Vector2(width * hp, 3)), DAMAGE_BAR)


static func _label(
	canvas: Node2D, point: Vector2, message: String, color: Color, size: int
) -> void:
	canvas.draw_string(
		ThemeDB.fallback_font, point, message, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, color
	)
