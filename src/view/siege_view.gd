class_name SiegeView
extends RefCounted
## Read-only silhouettes and threat markers for the siege sandbox.

const DAMAGE_BAR := Color("edba66")


static func terrain(
	canvas: Node2D,
	siege: SiegeBattle,
	tick: int,
	palette: Vector2i,
	frozen: bool,
	light: Color,
	buildings: Dictionary = {}
) -> void:
	var wall := siege.fortress
	StonewatchStructures.rampart_shadows(canvas, wall, light)
	for tower: SiegeTower in siege.towers.values():
		TowerArt.cast(canvas, MarchFortress.site_at(wall, tower.site), tower, light)
	CitadelBuildings.courtyard(canvas, siege, buildings, tick, light)
	for trap: SiegeTrap in siege.traps.values():
		_trap(canvas, trap, tick, frozen, light)
	MarchFortress.galleries(canvas, wall, light)
	for section in wall.segments:
		if not section.gate:
			_wall(canvas, siege, section, tick, palette, light)
	# Neighbouring wall walks rise into the gate band in projection. Lay the sill over them.
	for section in wall.segments:
		if section.gate:
			_wall(canvas, siege, section, tick, palette, light)
	_powder(canvas, siege, tick)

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
	canvas: Node2D,
	siege: SiegeBattle,
	section: SiegeSegment,
	tick: int,
	palette: Vector2i,
	light: Color
) -> void:
	var wall := siege.fortress
	var center := BattleSpace.project(wall.center(section), wall.height)
	MarchFortress.section(canvas, wall, section, light)
	var marker := center + Vector2(-16, 16)
	if section.hp == 0:
		_label(canvas, marker, "BREACH", Color("f1dcac"), 14)
	else:
		if section.hp < section.max_hp:
			_bar(canvas, marker, 31, float(section.hp) / section.max_hp)
		if section.gate and section.passable():
			_label(canvas, marker + Vector2(0, 17), "OPEN", Color("f1dcac"), 13)
	var towers := siege.towers_on(section.index)
	towers.sort_custom(func(a: SiegeTower, b: SiegeTower) -> bool: return a.site < b.site)
	for tower in towers:
		var foot := MarchFortress.site_at(wall, tower.site)
		MarchFortress.tower(canvas, siege, tower, tick, palette, light)
		if tower.hp > 0 and tower.hp < tower.max_hp(siege.catalog):
			_bar(
				canvas, foot + Vector2(-18, -135), 36, float(tower.hp) / tower.max_hp(siege.catalog)
			)
		if tower.heat_until > tick:
			_flame(canvas, foot - Vector2(0, 74), tick)
	if section.heat_until > tick:
		_flame(canvas, center + Vector2(0, 23), tick)


static func _machine_position(machine: SiegeMachine) -> Vector2:
	return BattleSpace.project(machine.pos) - Vector2(0, 10)


static func _machine(canvas: Node2D, siege: SiegeBattle, machine: SiegeMachine, tick: int) -> void:
	var point := _machine_position(machine)
	if machine.profile.mode == &"ram":
		FortressArt.ram(canvas, machine, point, tick)
		var contact := siege.fortress.face(siege.fortress.segments[machine.target_section], 1, 0)
		MarchFortress.stone_chips(
			canvas,
			BattleSpace.project(contact) - Vector2(0, 17),
			MarchFortress.ram_age(machine, tick)
		)
	elif not machine.active():
		canvas.draw_circle(point, 7, Color("4f4739"))
	elif machine.profile.mode == &"camp":
		CitadelBuildings.paint(canvas, CitadelBuildings.CAMP, point + Vector2(0, 12), 112)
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


static func _trap(canvas: Node2D, trap: SiegeTrap, tick: int, frozen: bool, light: Color) -> void:
	var point := BattleSpace.project(trap.position)
	MarchFieldworks.hazard(canvas, trap, tick, frozen, light)
	if trap.spent:
		_label(canvas, point + Vector2(-15, 16), "Spent", Color("e5dec2"), 13)


static func _powder(canvas: Node2D, siege: SiegeBattle, tick: int) -> void:
	var point := BattleSpace.project(siege.powder_position)
	MarchFortress.magazine(canvas, point, siege.powder_hp > 0)
	if siege.powder_heat > tick and siege.powder_hp > 0:
		_flame(canvas, point, tick)


static func _flame(canvas: Node2D, point: Vector2, tick: int) -> void:
	SiegeEffects.flame(canvas, point + Vector2(0, 18), tick)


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
