class_name MarchFieldworks
extends RefCounted
## Painted fieldworks sit inside the projected footprint of their simulation radius.

## A moat's slow ripples (tick * 0.018: a pose every four ticks) and a ward's pulse,
## sin(tick * 0.13: a pose every two), as CanvasLoops.
const WATER_PERIOD: float = 1.0 / 0.018
const WATER_FRAMES: int = 14
const WARD_PERIOD: float = TAU / 0.13
const WARD_FRAMES: int = 24
const ROOT := "res://assets/art/fortress/march/traps/"
const ART: Dictionary[StringName, Texture2D] = {
	&"stakes": preload(ROOT + "stakes.png"),
	&"moat": preload(ROOT + "moat.png"),
	&"tar": preload(ROOT + "pitch.png"),
	&"caltrops": preload(ROOT + "caltrops.png"),
	&"mine": preload(ROOT + "mine.png"),
	&"ward": preload(ROOT + "ward.png"),
}
const ICE := preload(ROOT + "ice.png")
const CRATER := preload(ROOT + "crater.png")
const ASH := preload(ROOT + "ash.png")


static func footprint(trap: SiegeTrap) -> Rect2:
	var radius := trap.profile.reach
	var half_size := Vector2(radius, radius * BattleSpace.DEPTH)
	return Rect2(BattleSpace.project(trap.position) - half_size, half_size * 2.0)


static func texture_for(trap: SiegeTrap, frozen: bool) -> Texture2D:
	var mode := trap.profile.mode
	if frozen and mode == &"moat":
		return ICE
	if trap.spent:
		if mode == &"mine":
			return CRATER
		if mode == &"tar":
			return ASH
	return ART.get(mode)


static func hazard(canvas: Node2D, trap: SiegeTrap, tick: int, frozen: bool, light: Color) -> void:
	var art := texture_for(trap, frozen)
	if art == null:
		return
	var area := footprint(trap)
	var pos := area.get_center()
	var radius := trap.profile.reach
	var mode := trap.profile.mode
	if mode == &"ward":
		area = _centered(area, 0.43)
	elif mode == &"mine" and not trap.spent:
		area = _centered(area, 0.68)
	canvas.draw_texture_rect(art, area, false, Color(light, 1.0))
	match mode:
		&"moat":
			if not frozen:
				_water(canvas, pos, radius, tick, light)
		&"tar":
			if trap.heat_until > tick and not trap.spent:
				_fire(canvas, pos, radius, tick)
		&"ward":
			_ward(canvas, pos, radius, tick, light)


static func _centered(area: Rect2, fraction: float) -> Rect2:
	var size := area.size * fraction
	return Rect2(area.get_center() - size * 0.5, size)


static func _water(canvas: Node2D, pos: Vector2, radius: float, tick: int, light: Color) -> void:
	var pose := func(at: float) -> void: _ripples(canvas, pos, radius, at, light)
	CanvasLoop.paint(canvas, tick, WATER_PERIOD, WATER_FRAMES, pose)


static func _ripples(
	canvas: Node2D, pos: Vector2, radius: float, tick: float, light: Color
) -> void:
	var tint := Color("a9d4c7") * Color(light, 1.0)
	for index in 4:
		var phase := fposmod(tick * 0.018 + index * 0.29, 1.0)
		var wave := sin(PI * phase)
		# The ditch runs north and south, a little east of the middle: glints one under another.
		var x := 0.02 + 0.1 * sin(index * 2.4) + (phase - 0.5) * 0.1
		var at := pos + Vector2(x, (index - 1.5) * 0.23) * radius
		var glint := PackedVector2Array(
			[at, at + Vector2(radius * 0.10 * wave, -1), at + Vector2(radius * 0.23 * wave, 0)]
		)
		canvas.draw_polyline(glint, Color(tint, wave * 0.68), 1.1, true)


static func _fire(canvas: Node2D, pos: Vector2, radius: float, tick: int) -> void:
	SiegeEffects.flame(canvas, pos + Vector2(-0.34, 0.12) * radius, tick + 3, 0.62)
	SiegeEffects.flame(canvas, pos + Vector2(0.30, 0.16) * radius, tick + 6, 0.69)
	SiegeEffects.flame(canvas, pos + Vector2(0.0, 0.32) * radius, tick, 0.9)


static func _ward(canvas: Node2D, pos: Vector2, radius: float, tick: int, light: Color) -> void:
	var pose := func(at: float) -> void: _ward_pose(canvas, pos, radius, at, light)
	CanvasLoop.paint(canvas, tick, WARD_PERIOD, WARD_FRAMES, pose)


static func _ward_pose(
	canvas: Node2D, pos: Vector2, radius: float, tick: float, light: Color
) -> void:
	var tint := Color("95d3d5") * Color(light, 1.0)
	var pulse := 0.36 + 0.09 * sin(tick * 0.13)
	canvas.draw_set_transform(pos, 0.0, Vector2(1.0, BattleSpace.DEPTH))
	canvas.draw_arc(Vector2.ZERO, radius, 0, TAU, 56, Color(tint, pulse * 0.68), 1.1, true)
	for i in 8:
		var angle := i * TAU / 8.0
		var outward := Vector2.from_angle(angle)
		var along := outward.orthogonal()
		var edge := outward * (radius - 2.0)
		var stroke := PackedVector2Array(
			[
				edge - outward * 12,
				edge - along * 5 - outward * 5,
				edge,
				edge + along * 5 - outward * 5,
				edge - outward * 12,
			]
		)
		canvas.draw_polyline(stroke, Color(tint, pulse + 0.28), 1.45, true)
	canvas.draw_set_transform(Vector2.ZERO)
