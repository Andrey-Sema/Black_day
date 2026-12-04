class_name MarchFortress
extends RefCounted
## Orthographic Blender bakes share a ground pivot across all states.
const ATLAS := preload("res://assets/art/fortress/march/ramparts.png")
const GATEHOUSE := preload("res://assets/art/fortress/march/gatehouse.png")
const CELL := Vector2(192, 224)
const FOOT := Vector2(96, 173)
const GATE_BREACH: int = 12
const WALL_BREACH: int = 3
const BURNT_MAGAZINE: int = 11
const GALLERY: int = 15
const GALLERY_SPAN: int = 108
## Where a wall tower's foot stands from the wall line (projected px): back in the courtyard,
## clear of the rampart, so the picture does not lean on the wall.
const TOWER_SETBACK := Vector2(-92, -6)
## How much deeper in the courtyard the second line of towers stands (TowerLines),
## so neighbours only touch instead of one picture standing over the next (a tower is about
## 140 px tall, a wall section only 85 px once projected).
const TOWER_ROW_STEP := Vector2(-56, 0)
## The gate's twin towers (tools/art/gate_towers.py): their outer face from the wall line, how
## far either stands along the wall from the gate's centre, how deep each is, and the height of
## the finial their pennons fly from (field px).
const GATE_TOWER_REACH: float = 74.0
const GATE_TOWER_SPREAD: float = 47.0
const GATE_TOWER_DEPTH: float = 32.0
const GATE_FINIAL: float = 167.0


static func stamp(
	canvas: Node2D, cell: int, foot: Vector2, color := Color.WHITE, texture: Texture2D = ATLAS
) -> void:
	canvas.draw_texture_rect_region(texture, Rect2(foot - FOOT, CELL), cell_region(cell), color)


static func cell_region(cell: int) -> Rect2:
	return Rect2(Vector2(cell % 4, cell / 4) * CELL * 2.0, CELL * 2.0)


static func galleries(canvas: Node2D, wall: SiegeFortress, light: Color) -> void:
	for edge: float in [wall.bounds.position.y - 28.0, wall.bounds.end.y + 40.0]:
		var corner := BattleSpace.project(Vector2(wall.x, edge))
		for i in ceili((wall.x - wall.bounds.position.x) / GALLERY_SPAN):
			var foot := corner - Vector2(42 + GALLERY_SPAN * i, 0)
			stamp(canvas, GALLERY, foot, Color(light, 1.0))


static func section(
	canvas: Node2D, wall: SiegeFortress, block: SiegeSegment, light: Color, masonry: int
) -> void:
	var foot := BattleSpace.project(wall.center(block))
	var tint := stone_tint(light, block.captured)
	if block.gate:
		stamp(canvas, gate_cell(block), foot, tint, GATEHOUSE)
		return
	stamp(canvas, wall_cell(block.state(), masonry), foot, tint)


static func wall_cell(damage: SiegeSegment.State, masonry: int) -> int:
	if damage == SiegeSegment.State.BREACHED:
		return WALL_BREACH
	return clampi(masonry, 0, KeepWorks.MAX_RANK) * 4 + damage


static func stone_tint(light: Color, captured: bool = false) -> Color:
	return Color(light, 1.0) * (Color("eab6aa") if captured else Color.WHITE)


## Pennons on the gate towers' finials while their roofs stand (damage below critical).
static func gate_pennons(
	canvas: Node2D, wall: SiegeFortress, block: SiegeSegment, tick: int, heraldry: int, light: Color
) -> void:
	if block.hp == 0 or block.state() >= SiegeSegment.State.CRITICAL:
		return
	var middle := wall.center(block)
	var x := wall.x + (GATE_TOWER_REACH + wall.half_width - 2.0) * 0.5
	for side: float in [-1.0, 1.0]:
		var tip := BattleSpace.project(Vector2(x, middle.y + side * GATE_TOWER_SPREAD), GATE_FINIAL)
		pennon(canvas, tip, tick, heraldry, block.index * 2 + int(side > 0), light)


## The two barriers are baked inside the masonry vault so its depth can occlude them.
static func gate_cell(block: SiegeSegment) -> int:
	if block.hp == 0:
		return GATE_BREACH
	var closure := int(not block.leaves_open) + 2 * int(not block.grate_raised)
	return block.state() * 4 + closure


static func tower(
	canvas: Node2D,
	siege: SiegeBattle,
	entry: SiegeTower,
	tick: int,
	palette: Vector2i,
	light: Color
) -> void:
	var block := siege.fortress.segments[entry.section]
	var foot := tower_foot(siege, entry.site)
	TowerArt.paint(canvas, foot, entry, siege, light)
	if entry.hp > 0:
		var heraldry := palette.y if block.captured else palette.x
		pennon(canvas, TowerArt.banner_anchor(foot, entry), tick, heraldry, entry.site, light)


## Foot of a tower standing at [param y] (field y) on its platform inside the wall.
static func site_at(wall: SiegeFortress, y: float) -> Vector2:
	return BattleSpace.project(Vector2(wall.x, y)) + TOWER_SETBACK


static func site(wall: SiegeFortress, block: SiegeSegment) -> Vector2:
	return site_at(wall, block.center())


## Foot of the tower at [param spot] of [param siege], in its line (TowerLines).
static func tower_foot(siege: SiegeBattle, spot: int) -> Vector2:
	var row := TowerLines.row(siege.towers.keys(), spot)
	var foot := site_at(siege.fortress, spot) + TOWER_ROW_STEP * row
	# A tower behind a neighbouring section can also cover the walk in this projection.
	var area := Rect2(foot - Vector2(55.0, 150.0), Vector2(110.0, 156.0))
	var depth := 0.0
	var elevation := siege.fortress.height * BattleSpace.HEIGHT
	for piece in siege.works.walls:
		if siege.works.attached_section(piece.center, piece.across) == null:
			continue
		var ground := siege.works.wall_rect(piece)
		var masonry: Rect2 = BattleSpace.PROJECTION * ground
		masonry.position.y -= elevation
		masonry.size.y += elevation
		if area.intersects(masonry):
			depth = maxf(depth, siege.fortress.x - siege.fortress.half_width - ground.position.x)
	return foot - Vector2(depth, 0.0)


## The standing or wrecked tower whose platform is under [param point] (canvas), or null.
static func pick_tower(siege: SiegeBattle, point: Vector2) -> SiegeTower:
	var best: SiegeTower
	var distance := 32.0
	for entry: SiegeTower in siege.towers.values():
		var gap := point.distance_to(tower_foot(siege, entry.site))
		if gap <= distance:
			best = entry
			distance = gap
	return best


static func pick_tower_body(siege: SiegeBattle, point: Vector2) -> SiegeTower:
	var picked: SiegeTower
	var nearest_foot := -INF
	for entry: SiegeTower in siege.towers.values():
		if entry.hp <= 0:
			continue
		var foot := tower_foot(siege, entry.site)
		if foot.y > nearest_foot and TowerArt.pick_bounds(foot, entry).has_point(point):
			picked = entry
			nearest_foot = foot.y
	return picked if picked != null else pick_tower(siege, point)


## Field y on the wall line for a click at [param point] on a tower platform (inside the
## wall), or NAN when the click is elsewhere.
static func platform_y(wall: SiegeFortress, point: Vector2) -> float:
	var foot := point - TOWER_SETBACK
	if absf(foot.x - BattleSpace.project(Vector2(wall.x, 0)).x) > 30.0:
		return NAN
	var y := foot.y / BattleSpace.DEPTH
	return y if y >= wall.bounds.position.y and y <= wall.bounds.end.y else NAN


static func pennon(
	canvas: Node2D, tip: Vector2, tick: int, heraldry: int, phase: int, light: Color
) -> void:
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
		var cloth := Heraldry.CLOTH[heraldry].lightened(0.15 + wave * 0.12) * Color(light, 1.0)
		canvas.draw_colored_polygon(
			PackedVector2Array(
				[last, next, next + Vector2(0, height), last + Vector2(0, last_height)]
			),
			cloth
		)
		canvas.draw_line(
			last + Vector2(0, last_height * .65),
			next + Vector2(0, height * .65),
			Heraldry.TRIM[heraldry] * Color(light, 1.0),
			1.5,
			true
		)
		last = next
		last_height = height


static func magazine(canvas: Node2D, foot: Vector2, intact: bool) -> void:
	if intact:
		CitadelBuildings.paint(canvas, CitadelBuildings.STORE, foot, 76.0)
	else:
		stamp(canvas, BURNT_MAGAZINE, foot)


static func ram_shift(machine: SiegeMachine, tick: int) -> float:
	if machine.state != SiegeMachine.State.WORK:
		return 0.0
	var rebound := SiegeEngineArt.work_age(machine, tick)
	if rebound >= 0 and rebound < 8:
		var settle := 1.0 - pow(1.0 - rebound / 8.0, 3.0)
		return lerpf(-17.0, 0.0, settle)
	var phase := 1.0 - clampf(float(machine.ready_at - tick) / machine.profile.period, 0.0, 1.0)
	var pull := smoothstep(0.18, 0.67, phase)
	return lerpf(12.0 * pull, -17.0, smoothstep(0.86, 1.0, phase))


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
