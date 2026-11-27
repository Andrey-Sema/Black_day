class_name MarchFortress
extends RefCounted
## Orthographic Blender bakes share a ground pivot across all states.
const ATLAS := preload("res://assets/art/fortress/march/ramparts.png")
const CELL := Vector2(192, 224)
const FOOT := Vector2(96, 173)
const WALK := preload("res://assets/art/fortress/march/wall_walk.png")
const CURTAIN := preload("res://assets/art/fortress/march/curtain.png")


static func stamp(canvas: Node2D, cell: int, foot: Vector2, color := Color.WHITE) -> void:
	var source := Rect2(Vector2(cell % 4, cell / 4) * CELL * 2.0, CELL * 2.0)
	canvas.draw_texture_rect_region(ATLAS, Rect2(foot - FOOT, CELL), source, color)


static func galleries(canvas: Node2D, wall: SiegeFortress) -> void:
	for edge: float in [wall.bounds.position.y - 28.0, wall.bounds.end.y + 40.0]:
		var corner := BattleSpace.project(Vector2(wall.x, edge))
		for i in ceili((wall.x - wall.bounds.position.x) / 108):
			var foot := corner - Vector2(42 + 108 * i, 0)
			stamp(canvas, 15, foot)
			canvas.draw_texture_rect(
				CURTAIN, Rect2(foot - Vector2(55, 47), Vector2(112, 51)), false
			)


static func section(canvas: Node2D, wall: SiegeFortress, block: SiegeSegment) -> void:
	var foot := BattleSpace.project(wall.center(block))
	var tint := Color("eab6aa") if block.captured else Color.WHITE
	stamp(canvas, (4 if block.gate else 0) + block.state(), foot, tint)
	if not block.gate and block.state() == SiegeSegment.State.INTACT:
		var start := BattleSpace.project(
			Vector2(wall.x - wall.half_width, block.band.x), wall.height
		)
		var size := Vector2(wall.half_width * 2, (block.band.y - block.band.x) * BattleSpace.DEPTH)
		var strip := floorf(WALK.get_height() / 4.0)
		var uv := Rect2(0, (block.index % 4) * strip, WALK.get_width(), strip)
		canvas.draw_texture_rect_region(WALK, Rect2(start, size), uv, tint)
	if block.gate and block.hp > 0:
		if not block.leaves_open:
			stamp(canvas, 12, foot)
		if not block.grate_raised:
			stamp(canvas, 13, foot)


static func tower(
	canvas: Node2D, siege: SiegeBattle, entry: SiegeTower, tick: int, palette: Vector2i
) -> void:
	var block := siege.fortress.segments[entry.section]
	var foot := site_at(siege.fortress, entry.site)
	var state := 0
	if entry.hp <= 0:
		state = 2
	elif entry.hp * 2 < entry.max_hp(siege.catalog):
		state = 1
	elif entry.level >= 2:
		state = 3
	stamp(canvas, 8 + state, foot)
	if state != 2:
		var heraldry := palette.y if block.captured else palette.x
		var texture := CitadelBuildings.DAMAGED_TOWER if state == 1 else CitadelBuildings.TOWER
		var width := 61.0 if state != 3 else 67.0
		var lift := width * texture.get_height() / texture.get_width()
		CitadelBuildings.paint(canvas, texture, foot, width)
		pennon(canvas, foot - Vector2(0, lift * 0.94), tick, heraldry, entry.site)


## Foot of a tower standing at [param y] (field y) on its platform inside the wall.
static func site_at(wall: SiegeFortress, y: float) -> Vector2:
	return BattleSpace.project(Vector2(wall.x, y)) + Vector2(-63, -6)


static func site(wall: SiegeFortress, block: SiegeSegment) -> Vector2:
	return site_at(wall, block.center())


## The standing or wrecked tower whose platform is under [param point] (canvas), or null.
static func pick_tower(siege: SiegeBattle, point: Vector2) -> SiegeTower:
	var best: SiegeTower
	var distance := 32.0
	for entry: SiegeTower in siege.towers.values():
		var gap := point.distance_to(site_at(siege.fortress, entry.site))
		if gap <= distance:
			best = entry
			distance = gap
	return best


## Field y on the wall line for a click at [param point] on a tower platform (inside the
## wall), or NAN when the click is elsewhere.
static func platform_y(wall: SiegeFortress, point: Vector2) -> float:
	var foot := point + Vector2(63, 6)
	if absf(foot.x - BattleSpace.project(Vector2(wall.x, 0)).x) > 30.0:
		return NAN
	var y := foot.y / BattleSpace.DEPTH
	return y if y >= wall.bounds.position.y and y <= wall.bounds.end.y else NAN


static func pennon(canvas: Node2D, tip: Vector2, tick: int, heraldry: int, phase: int) -> void:
	tip -= Vector2(0, 24)
	canvas.draw_line(tip + Vector2(1, 26), tip, Color("655040"), 2.2, true)
	canvas.draw_circle(tip, 2, Color("eac881"))
	var seam := tip + Vector2(0, 3)
	var last := seam
	var last_height := 12.0
	for i in range(1, 9):
		var u := i / 8.0
		var wave := sin(tick * 0.26 + phase * 1.3 - u * 6.4)
		var next := seam + Vector2(u * 36, u * (wave * 4.2 + 1.8))
		var height := lerpf(12.0, 0.6, u)
		var cloth := Heraldry.CLOTH[heraldry].lightened(0.15 + wave * 0.12)
		canvas.draw_colored_polygon(
			PackedVector2Array(
				[last, next, next + Vector2(0, height), last + Vector2(0, last_height)]
			),
			cloth
		)
		canvas.draw_line(
			last + Vector2(0, last_height * .65),
			next + Vector2(0, height * .65),
			Heraldry.TRIM[heraldry],
			1.5,
			true
		)
		last = next
		last_height = height


static func magazine(canvas: Node2D, foot: Vector2, intact: bool) -> void:
	if intact:
		CitadelBuildings.paint(canvas, CitadelBuildings.STORE, foot, 76.0)
	else:
		stamp(canvas, 14, foot)


static func ram_age(machine: SiegeMachine, tick: int) -> int:
	if machine.state != SiegeMachine.State.WORK or machine.shots == 0:
		return -1
	return tick - (machine.ready_at - machine.profile.period)


static func ram_shift(machine: SiegeMachine, tick: int) -> float:
	if machine.state != SiegeMachine.State.WORK:
		return 0.0
	var left := clampf(float(machine.ready_at - tick) / machine.profile.period, 0.0, 1.0)
	var pull := smoothstep(0.0, 0.65, 1.0 - left)
	return (
		lerpf(12.0 * pull, -17.0, 1.0 - smoothstep(0.0, 0.10, left))
		if ram_age(machine, tick) != 0
		else -17.0
	)


static func stone_chips(canvas: Node2D, point: Vector2, age: int) -> void:
	if age < 0 or age > 9:
		return
	var t := age / 9.0
	for i in 8:
		var vx := 5.0 + fmod(i * 13.6, 31.0)
		var vy := 12.0 + fmod(i * 8.7, 29.0)
		var pos := point + Vector2(vx * t, -vy * t + 28.0 * t * t + i % 3)
		var dust := Color(0.82, 0.74, 0.57, (1.0 - t) * 0.52)
		canvas.draw_circle(pos, 2.0 + 4.0 * t, dust)
		canvas.draw_line(pos, pos + Vector2(2.4, -2), Color(0.36, 0.30, 0.23, 1.0 - t), 1.8, true)
