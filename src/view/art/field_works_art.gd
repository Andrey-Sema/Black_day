class_name FieldWorksArt
extends RefCounted
## Walls and towers the defenders built on the open field (FieldWorks): lengths of the keep's
## own rampart, the same masonry and paved walk whichever way they run (0.20.0, a playtest: "one
## style for every wall, no fence"), and towers from the tower atlas standing on their own
## footing. The castle's inner walls, its keep and the houses of the court stand among them: all
## are drawn back to front, so a house before a wall covers it and one behind it is covered.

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
## Source-space walk in bake_gatehouse.py (not the picking height). These are crops of
## the original bakes: no extra texture, colour ramp, shadow or dynamic readback.
const WALK := 80.0
const BACK_COPING := Rect2(64, 156, 128, 26)
const FRONT_FACE := Rect2(92, 257, 31, 116)
const PAVING := Rect2(165, 142, 54, 169)
const EDGE_EPS := 0.1


static func paint(
	canvas: Node2D,
	siege: SiegeBattle,
	light: Color,
	plots: Array[CitadelBuildings.Plot] = [],
	tick: int = 0,
	ruins: FieldDamageRuins = null,
	town: CourtTown.Town = null
) -> void:
	var works := siege.works
	var tint := MarchFortress.stone_tint(light)
	var areas: Dictionary[FieldWall, Rect2] = {}
	var grounds: Array[Rect2] = []
	for wall in works.walls:
		var area := works.wall_rect(wall)
		grounds.append(area)
		if wall.hp * 3 > wall.max_hp:
			areas[wall] = area
	var court := CourtArt.of(siege.fortress) if works.unified_walls else null
	var laid: Array[FieldWall] = []
	for entry in depth_order(siege, plots, ruins, town):
		if entry[1] is int:
			var foot: Vector2 = entry[2]
			var damage := DataConvert.to_int(entry[3]) as StructureDamageArt.Stage
			court.tower(canvas, DataConvert.to_int(entry[1]), foot, tint, damage)
		elif entry[1] is SiegeKeep:
			CitadelBuildings.keep(canvas, siege, light)
		elif entry[1] is CitadelBuildings.Plot:
			CitadelBuildings.building_at(canvas, entry[1] as CitadelBuildings.Plot, tick, light)
		elif entry[1] is CourtTown.Piece:
			CourtTown.paint(canvas, entry[1] as CourtTown.Piece, tick, light)
		elif entry[1] is FieldWall and court != null:
			var piece := entry[1] as FieldWall
			_court_wall(canvas, court, piece, works.wall_rect(piece), light, grounds)
		elif entry[1] is FieldWall:
			var piece := entry[1] as FieldWall
			var area := works.wall_rect(piece)
			_wall(canvas, area, piece, light, areas)
			# A critical breach in the bake must not be paved over.
			if areas.has(piece):
				for other in laid:
					_join(canvas, area, areas[other], light)
				laid.append(piece)
		else:
			_tower(canvas, siege, entry[1] as SiegeTower, light)


## Everything that stands on the ground within and before the castle, the farthest first:
## [field y of its near edge, what stands there: FieldWall, SiegeTower, SiegeKeep, a Plot or
## the row of a tower of CourtArt with its foot].
static func depth_order(
	siege: SiegeBattle,
	plots: Array[CitadelBuildings.Plot],
	ruins: FieldDamageRuins = null,
	town: CourtTown.Town = null
) -> Array[Array]:
	var works := siege.works
	var order: Array[Array] = [[siege.court.y, siege.keep]]
	for plot in plots:
		order.append([plot.building.point.y, plot])
	if town != null:
		for piece in town.pieces:
			order.append([piece.point.y, piece])
	var grounds: Array[Rect2] = []
	for wall in works.walls:
		var area := works.wall_rect(wall)
		grounds.append(area)
		order.append([area.end.y, wall])
	for tower in works.towers:
		order.append([works.tower_rect(tower).end.y, tower])
	if ruins != null:
		for wall in ruins.walls:
			order.append([works.wall_rect(wall).end.y, wall])
	var court := CourtArt.of(siege.fortress) if works.unified_walls else null
	if court != null:
		# Include only known ruins of real supports. Never create a decorative drum at an
		# unused site or from an absent wall in an old save.
		if ruins != null:
			for wall in ruins.walls:
				grounds.append(works.wall_rect(wall))
		var feet := court.standing(siege.fortress, grounds)
		var margin := siege.fortress.half_width + CourtArt.TOUCH
		for row in feet:
			var foot := feet[row]
			var stage := court.drum_stage(works, foot, margin, ruins)
			if stage >= 0:
				order.append([foot.y + siege.fortress.half_width, row, foot, stage])
	order.sort_custom(
		func(a: Array, b: Array) -> bool:
			return DataConvert.to_float(a[0]) < DataConvert.to_float(b[0])
	)
	return order


static func pick_wall(siege: SiegeBattle, point: Vector2) -> FieldWall:
	var works := siege.works
	for wall in works.walls:
		var area: Rect2 = BattleSpace.PROJECTION * works.wall_rect(wall)
		var attached := works.attached_section(wall.center, wall.across)
		var height := (
			siege.fortress.height if works.unified_walls or attached != null else WALL_HEIGHT
		)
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


static func damage_source(works: FieldWorks, wall: FieldWall) -> Texture2D:
	if not wall.across:
		return MarchFortress.ATLAS
	var area := works.wall_rect(wall)
	return (
		MarchFortress.RING_CURTAIN
		if is_equal_approx(area.size.y, RAMPART_THICKNESS)
		else FIELD_ATLAS
	)


static func _wall(
	canvas: Node2D, area: Rect2, wall: FieldWall, light: Color, areas: Dictionary[FieldWall, Rect2]
) -> void:
	var worn := 0 if wall.hp * 3 > wall.max_hp * 2 else (1 if wall.hp * 3 > wall.max_hp else 2)
	if wall.hp <= 0:
		worn = MarchFortress.WALL_BREACH
	var tint := Color(light, 1.0) * (Color("d9c3b0") if worn > 0 else Color.WHITE)
	if wall.level == 2:
		tint *= Color("e2d3a9")
	var cell := MarchFortress.CELL
	var source := Rect2(Vector2(worn, decor(wall)) * cell * 2.0, cell * 2.0)
	var foot := BattleSpace.project(area.get_center())
	if wall.across:
		# Use the castle's actual return bake, not a stretched legacy cross wall.
		var unified := is_equal_approx(area.size.y, RAMPART_THICKNESS)
		var along := area.size.x / RAMPART_LENGTH
		var scale := Vector2(along, area.size.y / RAMPART_THICKNESS if unified else along)
		var rect := Rect2(foot - MarchFortress.FOOT * scale, cell * scale)
		var atlas := MarchFortress.RING_CURTAIN if unified else FIELD_ATLAS
		var replacement := MarchFortress.damaged_atlas(atlas, wall.hp, wall.max_hp)
		if replacement != null:
			atlas = replacement
			source.position.x = 0.0
		canvas.draw_texture_rect_region(atlas, rect, source, tint)
	else:
		var atlas := MarchFortress.ATLAS
		var replacement := MarchFortress.damaged_atlas(atlas, wall.hp, wall.max_hp)
		if replacement != null:
			atlas = replacement
			source.position.x = 0.0
		_upright(canvas, area, source, tint, areas, areas.has(wall), atlas)
	if wall.hp > 0:
		_health(canvas, area, wall)


## A wall in the stone of the castle: worn ones take cracks, not another picture.
static func _court_wall(
	canvas: Node2D,
	court: CourtArt,
	wall: FieldWall,
	area: Rect2,
	light: Color,
	grounds: Array[Rect2]
) -> void:
	var tint := MarchFortress.stone_tint(light)
	if wall.level == 2:
		tint *= Color("efe4c8")
	var damage := StructureDamageArt.stage(wall.hp, wall.max_hp)
	var painted := court.paint(canvas, area, wall.across, tint, grounds, damage)
	if wall.hp <= 0:
		if not painted:
			_wall(canvas, area, wall, light, {})
		return
	if not painted and wall.hp * 3 <= wall.max_hp * 2:
		var count := 2 if wall.hp * 3 > wall.max_hp else 5
		CastleCracks.across(canvas, area, CastleArt.WALK_LIFT / BattleSpace.HEIGHT, wall.id, count)
	_health(canvas, area, wall)


static func _health(canvas: Node2D, area: Rect2, wall: FieldWall) -> void:
	var at := BattleSpace.project(area.get_center(), WALL_HEIGHT + 30.0) - Vector2(18.0, 0.0)
	var bar := func(on: Node2D) -> void: SiegeView.condition_bar(on, at, 36.0, wall.hp, wall.max_hp)
	SiegeView.health_bar(canvas, bar)


static func _upright(
	canvas: Node2D,
	area: Rect2,
	source: Rect2,
	tint: Color,
	areas: Dictionary[FieldWall, Rect2],
	joinable: bool,
	atlas: Texture2D = MarchFortress.ATLAS
) -> void:
	var cell := MarchFortress.CELL
	var foot := BattleSpace.project(area.get_center())
	var scale := Vector2(area.size.x / RAMPART_THICKNESS, area.size.y / RAMPART_LENGTH)
	var rect := Rect2(foot - MarchFortress.FOOT * scale, cell * scale)
	if is_equal_approx(area.size.x, RAMPART_THICKNESS):
		# Shorten only the walk along y. The exposed south face keeps its baked height.
		var shift := (1.0 - scale.y) * WALK * BattleSpace.HEIGHT
		if shift > 0.0:
			var face := source
			face.position.y += 311
			face.size.y -= 311
			var target := Rect2(
				rect.position + Vector2(0, 155.5 * scale.y - shift),
				Vector2(rect.size.x, face.size.y * 0.5)
			)
			canvas.draw_texture_rect_region(atlas, target, face, tint)
			rect.position.y -= shift
			rect.size.y = 155.5 * scale.y
			source.size.y = 311
	var left := true
	var right := true
	if joinable:
		for next: Rect2 in areas.values():
			if not is_equal_approx(next.position.y, area.position.y):
				continue
			if absf(next.end.x - area.position.x) <= EDGE_EPS:
				left = false
			if absf(next.position.x - area.end.x) <= EDGE_EPS:
				right = false
	if not left or not right:
		# Split above the paving: omit only the two protruding inner merlons.
		var header := 141.0
		var drop := header * scale.y * 0.5
		if left or right:
			var offset := 0.0 if left else cell.x
			var tip := Rect2(
				rect.position + Vector2(offset * scale.x * 0.5, 0), Vector2(rect.size.x * 0.5, drop)
			)
			var crop := Rect2(source.position + Vector2(offset, 0), Vector2(cell.x, header))
			canvas.draw_texture_rect_region(atlas, tip, crop, tint)
		rect.position.y += drop
		rect.size.y -= drop
		source.position.y += header
		source.size.y -= header
	canvas.draw_texture_rect_region(atlas, rect, source, tint)


## Only the touching length, in ground coordinates. A corner point, a gap (including
## SEALED_GAP) or a real overlap is not a shared edge; leave the two silhouettes alone.
static func joint(a: Rect2, b: Rect2) -> Rect2:
	var start := a.position.max(b.position)
	var span := a.end.min(b.end) - start
	if absf(span.x) <= EDGE_EPS and span.y > EDGE_EPS:
		return Rect2(start, Vector2(0.0, span.y))
	if absf(span.y) <= EDGE_EPS and span.x > EDGE_EPS:
		return Rect2(start, Vector2(span.x, 0.0))
	return Rect2()


## Only the shared coping is replaced. Slabs continue the staggered joints in the bake;
## don't scale an entire wall to twice its width (or put a second parapet in the middle).
static func _pave(canvas: Node2D, rect: Rect2, tint: Color) -> void:
	if not rect.has_area():
		return
	var columns := maxi(1, roundi(rect.size.x / 8.0))
	var pitch := rect.size.x / columns
	for index in range(0, columns, 3):
		var at := rect.position + Vector2.RIGHT * pitch * index
		var source := PAVING
		var count := mini(columns - index, 3)
		source.size.x *= count / 3.0
		source.size.y = minf(PAVING.size.y, rect.size.y * 2.0)
		if index % 2 == 1:
			source.position.y = PAVING.end.y - source.size.y
		var target := Rect2(at, Vector2(pitch * count, rect.size.y))
		canvas.draw_texture_rect_region(MarchFortress.ATLAS, target, source, tint)


static func _join(canvas: Node2D, a: Rect2, b: Rect2, light: Color) -> void:
	var edge := joint(a, b)
	if edge == Rect2():
		return
	var tint := Color(light, 1.0)
	var rise := (
		WALK
		if is_equal_approx(minf(a.size.x, a.size.y), RAMPART_THICKNESS)
		else WALK * maxf(a.size.x, a.size.y) / RAMPART_LENGTH
	)
	var across := a.size.x > a.size.y
	var origin := BattleSpace.project(edge.position, rise)
	if across != (b.size.x > b.size.y):
		var upright := b if across else a
		_tee(canvas, edge, upright, origin, tint)
	elif across and edge.size.x > 0.0:
		# Front and rear merlons of two touching cross runs overlap in projection.
		var band := 21.0 if is_equal_approx(a.size.y, RAMPART_THICKNESS) else 16.0
		_pave(canvas, Rect2(origin - Vector2(0, band), Vector2(edge.size.x, band + 8.0)), tint)
		for right: bool in [false, true]:
			var corner := origin + Vector2(edge.size.x - 5.0 if right else 0.0, -band)
			var crop := Rect2(242 if right else 126, 142, 16, 54)
			canvas.draw_texture_rect_region(
				MarchFortress.ATLAS, Rect2(corner, Vector2(5, band + 8.0)), crop, tint
			)
	elif not across and edge.size.y > 0.0:
		var covered := edge.size.y * BattleSpace.DEPTH
		var half := a.size.x * 0.295
		_pave(canvas, Rect2(origin - Vector2(half, 0), Vector2(half * 2, covered)), tint)
		if is_equal_approx(a.end.y, b.end.y):
			var foot := BattleSpace.project(edge.end)
			var face := Rect2(
				origin + Vector2(-7, covered), Vector2(14, foot.y - origin.y - covered)
			)
			canvas.draw_texture_rect_region(FIELD_ATLAS, face, FRONT_FACE, tint)


static func _tee(canvas: Node2D, edge: Rect2, upright: Rect2, at: Vector2, tint: Color) -> void:
	if edge.size.y > 0.0:
		# The branch joins the side of a run. Turn its outside coping round the elbow.
		var dx := upright.get_center().x - edge.position.x
		var left := minf(0.0, dx)
		var length := edge.size.y * BattleSpace.DEPTH
		if length < 13.0:
			return
		if is_equal_approx(edge.position.y, upright.position.y):
			var cap := Rect2(at + Vector2(2.0 * left, -12), Vector2(absf(dx) * 2.0, 12))
			canvas.draw_texture_rect_region(MarchFortress.RING_CURTAIN, cap, BACK_COPING, tint)
		_pave(canvas, Rect2(at + Vector2(left, 0), Vector2(absf(dx), length - 9.0)), tint)
	else:
		# The branch joins a long cross wall: leave intact merlons on both flanks.
		var cut := edge.size.x * 0.18
		_pave(canvas, Rect2(at + Vector2(cut, -16), Vector2(edge.size.x - 2 * cut, 23)), tint)


## The curtain is drawn *after* field works. Open its inner coping only within the
## actual contact, before section towers/health bars. No join to a gate or a breach.
static func curtain(canvas: Node2D, works: FieldWorks, block: SiegeSegment, light: Color) -> void:
	if (
		works.walls.is_empty()
		or block.gate
		or block.dismantled
		or block.state() >= SiegeSegment.State.CRITICAL
	):
		return
	var wall := works.fortress
	var center := wall.center(block)
	var front := Rect2(
		center.x - wall.half_width, block.band.x, wall.half_width * 2, block.band.y - block.band.x
	)
	var tint := MarchFortress.stone_tint(light, block.captured)
	for piece in works.walls:
		var area := works.wall_rect(piece)
		var edge := joint(front, area)
		if edge.size.y <= 0.0:
			continue
		var at := BattleSpace.project(edge.position, wall.height)
		if piece.across:
			if FortificationJoints.touches(works, piece.center, true):
				_tee(canvas, edge, front, at, tint)
		elif works.attached_section(piece.center, false) == block:
			var half := wall.half_width * 0.59
			_pave(
				canvas,
				Rect2(at - Vector2(half, 0), Vector2(half * 2, edge.size.y * BattleSpace.DEPTH)),
				tint
			)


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
	if tower.hp <= 0:
		return
	var at := foot + Vector2(-18, -135)
	var bar := func(on: Node2D) -> void:
		SiegeView.condition_bar(on, at, 36.0, tower.hp, tower.max_hp(siege.catalog))
	SiegeView.health_bar(canvas, bar)
