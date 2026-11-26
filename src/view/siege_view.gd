class_name SiegeView
extends RefCounted
## Read-only silhouettes and threat markers for the siege sandbox.

const DAMAGE_BAR := Color("edba66")


static func terrain(
	canvas: Node2D, siege: SiegeBattle, tick: int, palette: Vector2i, frozen: bool
) -> void:
	var wall := siege.fortress
	StonewatchStructures.rampart_shadows(canvas, wall)
	var keep := BattleSpace.project(Vector2(siege.objective_x, wall.bounds.get_center().y))
	StonewatchStructures.keep(canvas, keep)
	for trap: SiegeTrap in siege.traps.values():
		_trap(canvas, trap, tick, frozen)
	StonewatchStructures.rampart_faces(canvas, wall)
	for section in wall.segments:
		_wall(canvas, siege, section, tick, palette)
	_powder(canvas, siege, tick)
	canvas.draw_line(keep + Vector2(0, 27), keep + Vector2(0, 120), Color("d9c493"), 2.0)
	_label(canvas, keep + Vector2(-22, 51), "KEEP", Color("f2e6c3"), 15)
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


static func _wall(
	canvas: Node2D, siege: SiegeBattle, section: SiegeSegment, tick: int, palette: Vector2i
) -> void:
	var wall := siege.fortress
	var center := BattleSpace.project(wall.center(section), wall.height)
	FortressArt.wall(canvas, siege, section, center)
	var marker := center + Vector2(-16, 16)
	if section.hp == 0:
		_label(canvas, marker, "BREACH", Color("f1dcac"), 14)
	else:
		_bar(canvas, marker, 31, float(section.hp) / section.max_hp)
		if section.gate and section.passable():
			_label(canvas, marker + Vector2(0, 17), "OPEN", Color("f1dcac"), 13)
	var tower: SiegeTower = siege.towers.get(section.index)
	if tower != null:
		FortressArt.tower(canvas, siege, tower, center, tick, palette)
		if tower.hp > 0:
			_bar(
				canvas,
				center + Vector2(-18, -51),
				36,
				float(tower.hp) / tower.max_hp(siege.catalog)
			)
		if tower.heat_until > tick:
			_flame(canvas, center - Vector2(0, 44), tick)
	if section.heat_until > tick:
		_flame(canvas, center + Vector2(0, 23), tick)


static func _machine_position(machine: SiegeMachine) -> Vector2:
	return BattleSpace.project(machine.pos) - Vector2(0, 10)


static func _machine(canvas: Node2D, siege: SiegeBattle, machine: SiegeMachine, tick: int) -> void:
	var point := _machine_position(machine)
	if machine.profile.mode == &"ram":
		FortressArt.ram(canvas, machine, point, tick)
	elif not machine.active():
		canvas.draw_circle(point, 7, Color("4f4739"))
	elif machine.profile.mode == &"access":
		_ladder(canvas, siege, machine, point)
	else:
		_silhouette(canvas, machine, point)
	if not machine.active():
		return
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
	var direction := top - point
	var width := 10.0 if machine.profile.id == &"ladder" else 18.0
	canvas.draw_set_transform(point, direction.angle() + PI * 0.5)
	canvas.draw_texture_rect(
		FortressArt.LADDER,
		Rect2(-width * 0.5, -direction.length(), width, direction.length()),
		false
	)
	canvas.draw_set_transform(Vector2.ZERO)


static func _trap(canvas: Node2D, trap: SiegeTrap, tick: int, frozen: bool) -> void:
	var point := BattleSpace.project(trap.position)
	var color := Color("662e22")
	match trap.profile.mode:
		&"ward":
			color = Color(0.29, 0.54, 0.69, 0.36)
		&"tar":
			color = Color("3e332d")
		&"stakes", &"caltrops":
			color = Color("8f7645")
	if trap.spent:
		color = Color("574940")
	if trap.profile.mode == &"moat" and not trap.spent:
		StonewatchStructures.moat(canvas, point, trap.profile.reach, tick, frozen)
	else:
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
		ThemeDB.fallback_font,
		point,
		UiText.t(message),
		HORIZONTAL_ALIGNMENT_LEFT,
		-1.0,
		size,
		color
	)
