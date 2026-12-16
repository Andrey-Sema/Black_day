class_name FieldWorksArt
extends RefCounted
## Walls and towers the defenders built on the open field (FieldWorks): lengths of the keep's
## own rampart, the same masonry and paved walk whichever way they run (0.20.0, a playtest: "one
## style for every wall, no fence"), and towers from the tower atlas standing on their own
## footing. Drawn back to front, so nearer works overlap farther ones.

## Height of a field wall (world px, raised by BattleSpace.HEIGHT on screen).
const WALL_HEIGHT: float = 38.0
## The keep's rampart sprite covers a section this long and the wall this thick (world px).
const RAMPART_LENGTH: float = 128.0
const RAMPART_THICKNESS: float = 64.0
## The rampart turned across the field and thinned to a field wall (tools/art/bake_gatehouse.py
## --field): the same cells as MarchFortress.ATLAS, one row per masonry rank.
const FIELD_ATLAS := preload("res://assets/art/fortress/march/field_walls.png")
## Masonry ranks a field wall borrows its decor from (quoins, patched stones, iron ties): the
## taller merlons of the last rank stay the keep's.
const DECOR_RANKS: int = 3


static func paint(canvas: Node2D, siege: SiegeBattle, light: Color) -> void:
	var works := siege.works
	if works.walls.is_empty() and works.towers.is_empty():
		return
	var order: Array[Array] = []
	for wall in works.walls:
		order.append([works.wall_rect(wall).end.y, wall])
	for tower in works.towers:
		order.append([works.tower_rect(tower).end.y, tower])
	order.sort_custom(
		func(a: Array, b: Array) -> bool:
			return DataConvert.to_float(a[0]) < DataConvert.to_float(b[0])
	)
	for entry in order:
		if entry[1] is FieldWall:
			_wall(canvas, works, entry[1] as FieldWall, light)
		else:
			_tower(canvas, siege, entry[1] as SiegeTower, light)


static func pick_wall(siege: SiegeBattle, point: Vector2) -> FieldWall:
	var works := siege.works
	for wall in works.walls:
		var area: Rect2 = BattleSpace.PROJECTION * works.wall_rect(wall)
		var attached := works.attached_section(wall.center, wall.across)
		var height := WALL_HEIGHT if attached == null else siege.fortress.height
		var rise := height * BattleSpace.HEIGHT
		area.position.y -= rise
		area.size.y += rise
		if area.has_point(point):
			return wall
	return null


static func pick_tower(siege: SiegeBattle, point: Vector2) -> SiegeTower:
	var picked: SiegeTower
	var nearest_foot := -INF
	for tower in siege.works.towers:
		var foot := tower_foot(siege, tower)
		var body := TowerArt.pick_bounds(foot, tower, INF, TowerArt.bearing(siege.fortress, tower))
		if foot.y > nearest_foot and body.has_point(point):
			picked = tower
			nearest_foot = foot.y
	return picked


static func tower_foot(siege: SiegeBattle, tower: SiegeTower) -> Vector2:
	var area := siege.works.tower_rect(tower)
	return BattleSpace.project(Vector2(area.get_center().x, area.end.y))


static func _wall(canvas: Node2D, works: FieldWorks, wall: FieldWall, light: Color) -> void:
	var area := works.wall_rect(wall)
	var worn := 0 if wall.hp * 3 > wall.max_hp * 2 else (1 if wall.hp * 3 > wall.max_hp else 2)
	var tint := Color(light, 1.0) * (Color("d9c3b0") if worn > 0 else Color.WHITE)
	if wall.level == 2:
		tint *= Color("e2d3a9")
	var cell := MarchFortress.CELL
	var source := Rect2(Vector2(worn, decor(wall)) * cell * 2.0, cell * 2.0)
	var foot := BattleSpace.project(area.get_center())
	if wall.across:
		# Baked thin and turned: only the length scales, so the masonry keeps its height.
		var along := area.size.x / RAMPART_LENGTH
		var rect := Rect2(foot - MarchFortress.FOOT * along, cell * along)
		canvas.draw_texture_rect_region(FIELD_ATLAS, rect, source, tint)
	else:
		# A length of the keep's own rampart, narrowed to the field wall's thickness.
		var scale := Vector2(area.size.x / RAMPART_THICKNESS, area.size.y / RAMPART_LENGTH)
		var rect := Rect2(foot - MarchFortress.FOOT * scale, cell * scale)
		canvas.draw_texture_rect_region(MarchFortress.ATLAS, rect, source, tint)
	var at := BattleSpace.project(area.get_center(), WALL_HEIGHT + 30.0) - Vector2(18.0, 0.0)
	var bar := func(on: Node2D) -> void:
		if wall.hp < wall.max_hp:
			on.draw_rect(Rect2(at, Vector2(36, 3)), Color("352e28"))
			on.draw_rect(Rect2(at, Vector2(36.0 * wall.hp / wall.max_hp, 3)), SiegeView.DAMAGE_BAR)
	SiegeView.health_bar(canvas, bar)


## The masonry rank whose decor [param wall] wears: fixed by where it stands, so neighbours
## differ and a wall never changes its look.
static func decor(wall: FieldWall) -> int:
	# Half a wall's length per step: walls laid end to end, either way, step by two.
	var spot := Vector2i((wall.center / 60.0).floor())
	return posmod(spot.x + spot.y * 2, DECOR_RANKS)


static func _tower(canvas: Node2D, siege: SiegeBattle, tower: SiegeTower, light: Color) -> void:
	var foot := tower_foot(siege, tower)
	TowerArt.cast(canvas, foot, tower, light)
	TowerArt.paint(canvas, foot, tower, siege, light)
	var at := foot + Vector2(-18, -135)
	var bar := func(on: Node2D) -> void:
		var most := tower.max_hp(siege.catalog)
		if tower.hp < most:
			on.draw_rect(Rect2(at, Vector2(36, 3)), Color("352e28"))
			on.draw_rect(Rect2(at, Vector2(36.0 * tower.hp / most, 3)), SiegeView.DAMAGE_BAR)
	SiegeView.health_bar(canvas, bar)
