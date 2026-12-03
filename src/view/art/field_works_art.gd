class_name FieldWorksArt
extends RefCounted
## Walls and towers the defenders built on the open field (FieldWorks): lengths of the keep's
## own rampart (or of the edge curtain, for walls across the field), and towers from the
## tower atlas standing on their own footing. Drawn back to front, so nearer works overlap
## farther ones.

## Height of a field wall (world px, raised by BattleSpace.HEIGHT on screen).
const WALL_HEIGHT: float = 38.0
## The keep's rampart sprite covers a section this long and the wall this thick (world px).
const RAMPART_LENGTH: float = 128.0
const RAMPART_THICKNESS: float = 64.0
## The curtain sprite: drawn width per world px of wall, and its height per width.
const CURTAIN_WIDTH: float = 1.04
const CURTAIN_ASPECT: float = 0.46
const CURTAIN := preload("res://assets/art/fortress/march/curtain.png")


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
		var area := siege.works.tower_rect(tower)
		var foot := BattleSpace.project(Vector2(area.get_center().x, area.end.y))
		var body := TowerArt.rect(foot, TowerArt.CELL, TowerArt.FOOT, TowerArt.scale_for(tower))
		var art := TowerArt.own_picture(tower.profile.id)
		if art != null:
			body = TowerArt.artillery_body(foot, tower.profile.id, art)
		if foot.y > nearest_foot and body.grow(-7.0).has_point(point):
			picked = tower
			nearest_foot = foot.y
	return picked


static func _wall(canvas: Node2D, works: FieldWorks, wall: FieldWall, light: Color) -> void:
	var area := works.wall_rect(wall)
	var worn := 0 if wall.hp * 3 > wall.max_hp * 2 else (1 if wall.hp * 3 > wall.max_hp else 2)
	var tint := Color(light, 1.0) * (Color("d9c3b0") if worn > 0 else Color.WHITE)
	if wall.level == 2:
		tint *= Color("e2d3a9")
	if wall.across:
		# The curtain the field's edge galleries use: a stretch of wall seen from the front.
		var foot := BattleSpace.project(Vector2(area.get_center().x, area.end.y))
		var width := area.size.x * CURTAIN_WIDTH
		var height := width * CURTAIN_ASPECT
		var rect := Rect2(foot - Vector2(width * 0.5, height * 0.92), Vector2(width, height))
		canvas.draw_texture_rect(CURTAIN, rect, false, tint)
	else:
		# A length of the keep's own rampart, narrowed to the field wall's thickness.
		var scale := Vector2(area.size.x / RAMPART_THICKNESS, area.size.y / RAMPART_LENGTH)
		var foot := BattleSpace.project(area.get_center())
		var cell := MarchFortress.CELL
		var source := Rect2(Vector2(worn % 4, worn / 4) * cell * 2.0, cell * 2.0)
		var rect := Rect2(foot - MarchFortress.FOOT * scale, cell * scale)
		canvas.draw_texture_rect_region(MarchFortress.ATLAS, rect, source, tint)
	if wall.hp < wall.max_hp:
		var bar := BattleSpace.project(area.get_center(), WALL_HEIGHT + 30.0) - Vector2(18.0, 0.0)
		canvas.draw_rect(Rect2(bar, Vector2(36, 3)), Color("352e28"))
		canvas.draw_rect(Rect2(bar, Vector2(36.0 * wall.hp / wall.max_hp, 3)), SiegeView.DAMAGE_BAR)


static func _tower(canvas: Node2D, siege: SiegeBattle, tower: SiegeTower, light: Color) -> void:
	var area := siege.works.tower_rect(tower)
	var foot := BattleSpace.project(Vector2(area.get_center().x, area.end.y))
	TowerArt.cast(canvas, foot, tower, light)
	TowerArt.paint(canvas, foot, tower, siege, light)
	if tower.hp < tower.max_hp(siege.catalog):
		var bar := foot + Vector2(-18, -135)
		canvas.draw_rect(Rect2(bar, Vector2(36, 3)), Color("352e28"))
		canvas.draw_rect(
			Rect2(bar, Vector2(36.0 * tower.hp / tower.max_hp(siege.catalog), 3)),
			SiegeView.DAMAGE_BAR
		)
