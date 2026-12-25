class_name MarchFortress
extends RefCounted
## Orthographic Blender bakes share a ground pivot across all states.
## A pennon's wave, sin(tick * 0.26 ...), repeats every TAU / 0.26 ticks: one pose a tick.
const PENNON_PERIOD: float = TAU / 0.26
const PENNON_FRAMES: int = 24
const CLOTH_CACHE: int = 256
const ATLAS := preload("res://assets/art/fortress/march/ramparts.png")
const GATEHOUSE := preload("res://assets/art/fortress/march/gatehouse.png")
const RING_CURTAIN := preload("res://assets/art/fortress/march/ring_curtain.png")
const RING_SIDE_64 := preload("res://assets/art/fortress/march/ring_curtain_64.png")
const RING_FRONT_64 := preload("res://assets/art/fortress/march/ring_front_64.png")
const RING_REAR_GATEHOUSE := preload("res://assets/art/fortress/march/ring_rear_gatehouse.png")
const RING_FRONT_GATE_64 := preload("res://assets/art/fortress/march/ring_front_gatehouse_64.png")
const RING_REAR_GATE_64 := preload("res://assets/art/fortress/march/ring_rear_gatehouse_64.png")
## One cell per ring corner (columns in SiegeRing.corners order), one row per masonry rank.
const RING_CORNERS := preload("res://assets/art/fortress/march/ring_corners.png")
const CELL := Vector2(192, 224)
## The walk slabs in cell 0 of ATLAS (texture px, joint to joint) that pave a bastion top.
const TERREPLEIN_SLABS := Rect2(166, 168, 53, 120)
const FOOT := Vector2(96, 173)
const GATE_BREACH: int = 12
const WALL_BREACH: int = 3
const BURNT_MAGAZINE: int = 11
## The powder magazine's first-level width (the courtyard plots are wider).
const MAGAZINE_WIDTH: float = 76.0
const GALLERY: int = 15
const GALLERY_SPAN: int = 108
const CURTAIN_MODULE_SPAN: float = 128.0
const HALF_MODULE_SPAN: float = 64.0
## Where a wall tower's foot stands from the wall line (projected px): back in the courtyard,
## clear of the rampart, so the picture does not lean on the wall.
const TOWER_SETBACK := Vector2(-CourtyardTowers.SETBACK, -6)
## How much deeper in the courtyard the second line of towers stands (TowerLines),
## so neighbours only touch instead of one picture standing over the next (a tower is about
## 140 px tall, a wall section only 85 px once projected).
const TOWER_ROW_STEP := Vector2(-CourtyardTowers.LINE_DEPTH, 0)
## The gate's twin towers (tools/art/gate_towers.py): their outer face from the wall line, how
## far either stands along the wall from the gate's centre, how deep each is, and the height of
## the finial their pennons fly from (field px).
const GATE_TOWER_REACH: float = RingTurretLayout.GATE_TOWER_REACH
const GATE_TOWER_SPREAD: float = RingTurretLayout.GATE_TOWER_SPREAD
const GATE_TOWER_DEPTH: float = 32.0
const GATE_FINIAL: float = 167.0

## What the season lays on open stone that is not a baked sprite (a bastion's terreplein):
## SeasonCap's cover, set around a draw by LandscapeLayer (alpha 0: none).
static var cover := Color.TRANSPARENT
## While it has an area, stamp() draws only the part of a cell inside it (screen px): the
## curtain drawn again in front of a corner tower's foot (SiegeView).
static var clip := Rect2()
static var _quad_order := _cloth_quads()
static var _damage_keys: Dictionary[Texture2D, String] = {}
## A pennon loop's poses by heraldry, phase and light (a few dozen on a castle).
static var _cloths: Dictionary[int, Array] = {}


static func stamp(
	canvas: Node2D, cell: int, foot: Vector2, color := Color.WHITE, texture: Texture2D = ATLAS
) -> void:
	var rect := Rect2(foot - FOOT, CELL)
	var region := cell_region(cell)
	if clip.has_area():
		# Only the part of the cell inside the clip (screen px; the atlas is 2 px per px).
		var kept := rect.intersection(clip)
		if not kept.has_area():
			return
		region = Rect2(region.position + (kept.position - rect.position) * 2.0, kept.size * 2.0)
		rect = kept
	canvas.draw_texture_rect_region(texture, rect, region, color)


static func cell_region(cell: int) -> Rect2:
	return Rect2(Vector2(cell % 4, cell / 4) * CELL * 2.0, CELL * 2.0)


static func galleries(canvas: Node2D, wall: SiegeFortress, light: Color) -> void:
	for edge: float in [wall.bounds.position.y - 28.0, wall.bounds.end.y + 40.0]:
		var corner := BattleSpace.project(Vector2(wall.x, edge))
		for i in ceili((wall.x - wall.bounds.position.x) / GALLERY_SPAN):
			var foot := corner - Vector2(42 + GALLERY_SPAN * i, 0)
			stamp(canvas, GALLERY, foot, Color(light, 1.0))


## The side curtain is baked along X in the same world projection, not turned on screen.
## Keep each return's sprite length tied to its actual module footprint.
static func return_section(
	canvas: Node2D,
	wall: SiegeFortress,
	block: SiegeSegment,
	light: Color,
	masonry: int,
	look: int = 0
) -> void:
	if block.dismantled:
		return
	var tint := stone_tint(light, block.captured)
	var rank := maxi(masonry, block.level - 1)
	var cell := wall_cell(block.state(), rank)
	if wall.ring.run_of(block) == 1:
		var foot := BattleSpace.project(wall.center(block))
		if block.gate:
			_stamp_gate(canvas, block, foot, tint, gate_atlas(wall, block), look)
		else:
			var atlas := _curtain_atlas(wall, block)
			var replacement := damaged_atlas(atlas, block.hp, block.max_hp)
			if replacement != null:
				atlas = replacement
				cell = wall_cell(SiegeSegment.State.INTACT, rank)
			# A side run goes down the screen: its modules meet on their copings (moss only),
			# so the strip just changes piece by place along the run.
			var along := Vector2(wall.center(block).y, 0.0)
			var piece := WallGrowth.dress(look, along, block.band.y - block.band.x)
			var drawn := _stamp_dressed(canvas, cell, foot, tint, atlas, look, piece)
			_draw_joint(canvas, wall, block, tint, true, drawn)
		return
	var area := wall.ring.rect(block)
	var short := _is_half_module(wall, block)
	var replacement := damaged_atlas(
		RING_SIDE_64 if short else RING_CURTAIN, block.hp, block.max_hp
	)
	if replacement != null:
		cell = wall_cell(SiegeSegment.State.INTACT, rank)
	var last := _across(canvas, area, cell, tint, short, look, replacement)
	_draw_joint(canvas, wall, block, tint, false, last)


## A curtain running across the screen (along x) over [param area], in whole sprite tiles;
## returns the texture of the last tile.
static func _across(
	canvas: Node2D,
	area: Rect2,
	cell: int,
	tint: Color,
	short: bool,
	look: int,
	replacement: Texture2D = null
) -> Texture2D:
	var atlas := RING_SIDE_64 if short else RING_CURTAIN
	if replacement != null:
		atlas = replacement
	var atlas_span := HALF_MODULE_SPAN if short else CURTAIN_MODULE_SPAN
	var tiles := maxi(1, roundi(area.size.x / atlas_span))
	var span := area.size.x / float(tiles)
	var scale := Vector2(span / atlas_span, 1.0)
	var dressed: Texture2D = atlas
	for tile in tiles:
		var x := area.position.x + (tile + 0.5) * span
		var foot := BattleSpace.project(Vector2(x, area.get_center().y))
		var rect := Rect2(foot - FOOT * scale, CELL * scale)
		var dress := WallGrowth.dress(look, Vector2(x, area.get_center().y), span)
		if replacement == null:
			dressed = WallGrowth.dressed(atlas, look, dress) if dress >= 0 else atlas
		canvas.draw_texture_rect_region(dressed, rect, cell_region(cell), tint)
	return dressed


## The bastion's paved top at wall height: the wall walk's own slabs (cell 0 of the rampart
## atlas) laid in courses, under the season's cover, so it matches the walks around it.
static func _terreplein(canvas: Node2D, area: Rect2, height: float, tint: Color) -> void:
	var a := BattleSpace.project(area.position, height)
	var b := BattleSpace.project(area.end, height)
	var paving := Color(Color.WHITE.lerp(Color(cover, 1.0), minf(1.0, cover.a * 1.15)) * tint, 1.0)
	var tile := TERREPLEIN_SLABS.size * 0.5
	var row := 0
	var y := a.y
	while y < b.y:
		var height_left := minf(tile.y, b.y - y)
		# Every other course starts half a slab in, as a laid floor does.
		var x := a.x - (tile.x * 0.5 if row % 2 == 1 else 0.0)
		while x < b.x:
			var left := maxf(x, a.x)
			var right := minf(x + tile.x, b.x)
			var source := Rect2(
				TERREPLEIN_SLABS.position + Vector2(left - x, 0.0) * 2.0,
				Vector2(right - left, height_left) * 2.0
			)
			canvas.draw_texture_rect_region(
				ATLAS, Rect2(left, y, right - left, height_left), source, paving
			)
			x += tile.x
		y += tile.y
		row += 1
	# The north parapet and the outer walk shade the slabs next to them (light from the
	# south-west, as the baked masonry).
	var shade := Color(Color("4a4236") * tint, 0.32)
	canvas.draw_rect(Rect2(a, Vector2(b.x - a.x, 7.0)), shade)
	canvas.draw_rect(Rect2(a, Vector2(5.0, b.y - a.y)), Color(shade, 0.2))


## A restrained seam through the walk at each gameplay module, set just inside the end
## so the next sprite cannot erase it. Copings keep their original authored shape. Drawn from
## the module's own [param texture] when it carries a seam stroke (WallGrowth.SEAM_ACROSS):
## a line between two sprites would cost two draw calls more.
static func _draw_joint(
	canvas: Node2D,
	wall: SiegeFortress,
	block: SiegeSegment,
	tint: Color,
	vertical: bool,
	texture: Texture2D = null
) -> void:
	if wall.ring == null or block.gate or block.hp <= 0:
		return
	var center := wall.center(block)
	var end := block.band.y - 5.0
	var half := wall.half_width * 0.40
	var a := Vector2(center.x - half, end) if vertical else Vector2(end, center.y - half)
	var b := Vector2(center.x + half, end) if vertical else Vector2(end, center.y + half)
	var start := BattleSpace.project(a, wall.height)
	var end_point := BattleSpace.project(b, wall.height)
	var ink := Color("45392c", 0.34) * tint
	var stroke := WallGrowth.SEAM_ACROSS if vertical else WallGrowth.SEAM_DOWN
	if texture != null and texture.has_meta(stroke):
		var region: Rect2 = texture.get_meta(stroke)
		var rect := (
			Rect2(start.x, start.y - 1.3, end_point.x - start.x, 2.6)
			if vertical
			else Rect2(start.x - 1.3, start.y, 2.6, end_point.y - start.y)
		)
		canvas.draw_texture_rect_region(texture, rect, region, ink)
		return
	canvas.draw_line(start, end_point, ink, 1.3, true)


static func ring_corners(
	canvas: Node2D, wall: SiegeFortress, near: bool, light: Color, masonry: int, look: int = 0
) -> void:
	var middle_y := wall.bounds.get_center().y
	for index in wall.ring.corners.size():
		var corner := wall.ring.corners[index]
		if (corner.y >= middle_y) == near and corner_stands(wall, corner):
			var foot := BattleSpace.project(corner)
			_stamp_dressed(canvas, corner_cell(index, masonry), foot, light, RING_CORNERS, look)


static func corner_cell(corner: int, masonry: int) -> int:
	return clampi(masonry, 0, KeepWorks.MAX_RANK) * 4 + corner


static func corner_stands(wall: SiegeFortress, corner: Vector2) -> bool:
	return CornerWatch.stands(wall, corner)


static func section(
	canvas: Node2D,
	wall: SiegeFortress,
	block: SiegeSegment,
	light: Color,
	masonry: int,
	look: int = 0
) -> void:
	if block.dismantled:
		return
	var foot := BattleSpace.project(wall.center(block))
	var tint := stone_tint(light, block.captured)
	if block.gate:
		_stamp_gate(canvas, block, foot, tint, gate_atlas(wall, block), look)
		return
	var atlas := _curtain_atlas(wall, block)
	var cell := wall_cell(block.state(), masonry)
	var replacement := damaged_atlas(atlas, block.hp, block.max_hp)
	if replacement != null:
		atlas = replacement
		cell = wall_cell(SiegeSegment.State.INTACT, masonry)
	var piece := WallGrowth.dress(look, wall.center(block), block.band.y - block.band.x)
	var drawn := _stamp_dressed(canvas, cell, foot, tint, atlas, look, piece)
	_draw_joint(canvas, wall, block, tint, true, drawn)


static func damage_key(atlas: Texture2D) -> String:
	if not _damage_keys.has(atlas):
		_damage_keys[atlas] = "walls/" + atlas.resource_path.get_file().get_basename()
	return _damage_keys[atlas]


static func damage_source(wall: SiegeFortress, block: SiegeSegment) -> Texture2D:
	if block.gate:
		return gate_atlas(wall, block)
	if wall.ring != null and block.index >= wall.segments.size() and wall.ring.run_of(block) != 1:
		return RING_SIDE_64 if _is_half_module(wall, block) else RING_CURTAIN
	return _curtain_atlas(wall, block)


static func damaged_atlas(atlas: Texture2D, hp: int, maximum: int) -> Texture2D:
	return StructureDamageArt.texture(
		damage_key(atlas), StructureDamageArt.stage(hp, maximum), atlas.get_size()
	)


static func _stamp_gate(
	canvas: Node2D, block: SiegeSegment, foot: Vector2, tint: Color, atlas: Texture2D, look: int
) -> void:
	var picture := damaged_atlas(atlas, block.hp, block.max_hp)
	var barrier := int(not block.leaves_open) + 2 * int(not block.grate_raised)
	if picture == null:
		_stamp_dressed(canvas, gate_cell(block), foot, tint, atlas, look)
	else:
		_stamp_dressed(canvas, barrier, foot, tint, picture, look)


## Stamps [param cell] of [param atlas] in the [param look]'s ivy, vines and moss
## (WallGrowth.dressed: stone and growth in one sprite). [param dress] -1 leaves the stone bare,
## else picks the module of the run's strip (WallGrowth.dress); gates and corners stand alone
## and always wear the first.
static func _stamp_dressed(
	canvas: Node2D,
	cell: int,
	foot: Vector2,
	tint: Color,
	atlas: Texture2D,
	look: int,
	dress: int = 0
) -> Texture2D:
	var dressed := atlas
	if dress >= 0 and not atlas.resource_path.begins_with(StructureDamageArt.ROOT):
		dressed = WallGrowth.dressed(atlas, look, dress)
	stamp(canvas, cell, foot, tint, dressed)
	return dressed


static func _curtain_atlas(wall: SiegeFortress, block: SiegeSegment) -> Texture2D:
	return RING_FRONT_64 if _is_half_module(wall, block) else ATLAS


## Use the same orientation and module length on the battlefield and on the gate card.
static func gate_atlas(wall: SiegeFortress, block: SiegeSegment) -> Texture2D:
	var shorter := _is_half_module(wall, block)
	if wall.ring != null and wall.ring.run_of(block) == 1:
		return RING_REAR_GATE_64 if shorter else RING_REAR_GATEHOUSE
	return RING_FRONT_GATE_64 if shorter else GATEHOUSE


static func _is_half_module(wall: SiegeFortress, block: SiegeSegment) -> bool:
	return wall.ring != null and is_equal_approx(block.band.y - block.band.x, HALF_MODULE_SPAN)


static func wall_cell(damage: SiegeSegment.State, masonry: int) -> int:
	if damage == SiegeSegment.State.BREACHED:
		return WALL_BREACH
	return clampi(masonry, 0, KeepWorks.MAX_RANK) * 4 + damage


static func stone_tint(light: Color, captured: bool = false) -> Color:
	return Color(light, 1.0) * (Color("eab6aa") if captured else Color.WHITE)


## The pennon on the gate tower's finial while its roof stands (damage below critical).
static func gate_pennons(
	canvas: Node2D, wall: SiegeFortress, block: SiegeSegment, tick: int, heraldry: int, light: Color
) -> void:
	if block.hp == 0 or block.state() >= SiegeSegment.State.CRITICAL:
		return
	var middle := wall.center(block)
	var outward := -1.0 if wall.ring != null and wall.ring.run_of(block) == 1 else 1.0
	var x := middle.x + outward * (GATE_TOWER_REACH + wall.half_width - 2.0) * 0.5
	# The curtains run down the screen: only the near (south) tower is drawn, since the far one
	# rose out of its roof (tools/art/single_gate_tower.py).
	var tip := BattleSpace.project(Vector2(x, middle.y + GATE_TOWER_SPREAD), GATE_FINIAL)
	pennon(canvas, tip, tick, heraldry, block.index * 2 + 1, light)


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
	var block := siege.fortress.segment(entry.section)
	var foot := tower_foot(siege, entry.site)
	TowerArt.paint(canvas, foot, entry, siege, light)
	var layered := FortressArtillery.index(entry)
	var bannered := layered >= 0 or WallTowerArt.shows(siege, entry)
	if entry.hp > 0 and (not bannered or block.captured):
		var heraldry := palette.y if block.captured else palette.x
		var anchor := TowerArt.banner_anchor(
			foot,
			entry,
			TowerArt.module_width(siege, entry),
			TowerArt.bearing(siege.fortress, entry)
		)
		if layered >= 0:
			anchor = FortressArtillery.mount(foot, layered) + Vector2(23.0, -39.0)
		pennon(canvas, anchor, tick, heraldry, entry.site, light)


## Foot of a tower standing at [param y] (field y) on its platform inside the wall.
static func site_at(wall: SiegeFortress, y: float) -> Vector2:
	return BattleSpace.project(Vector2(wall.x, y)) + TOWER_SETBACK


static func site(wall: SiegeFortress, block: SiegeSegment) -> Vector2:
	return site_at(wall, block.center())


## Foot of the tower at [param spot] of [param siege], in its line (TowerLines).
static func tower_foot(siege: SiegeBattle, spot: int) -> Vector2:
	var wall := siege.fortress
	var entry: SiegeTower = siege.towers.get(spot)
	var along := SiegeBattle.wall_site_along(spot)
	var block := WallTowerWorks.section_for(wall, spot)
	if block == null:
		return site_at(wall, along)
	var origin := wall.position_on(block, along)
	var outward := wall.outward(block)
	if TowerArt.inset(wall, entry, block):
		return BattleSpace.project(wall.center(block))
	var row := (
		TowerLines.of(siege, entry) if entry != null else TowerLines.row(siege.towers.keys(), spot)
	)
	var foot := (
		BattleSpace.project(origin)
		+ Vector2(outward.x * (TOWER_SETBACK.x + TOWER_ROW_STEP.x * row), TOWER_SETBACK.y)
	)
	# A tower behind a neighbouring section can also cover the walk in this projection.
	var area := Rect2(foot - Vector2(55.0, 150.0), Vector2(110.0, 156.0))
	var depth := 0.0
	var elevation := wall.height * BattleSpace.HEIGHT
	for piece in siege.works.walls:
		var attached := siege.works.attached_section(piece.center, piece.across)
		if not wall.same_run(block, attached):
			continue
		var ground := siege.works.wall_rect(piece)
		var masonry: Rect2 = BattleSpace.PROJECTION * ground
		masonry.position.y -= elevation
		masonry.size.y += elevation
		if area.intersects(masonry):
			var extra := (
				origin.x - wall.half_width - ground.position.x
				if outward.x > 0.0
				else ground.end.x - origin.x - wall.half_width
			)
			depth = maxf(depth, extra)
	return foot - Vector2(outward.x * depth, 0.0)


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
		var bounds := TowerArt.pick_bounds(
			foot,
			entry,
			TowerArt.module_width(siege, entry),
			TowerArt.bearing(siege.fortress, entry)
		)
		if foot.y > nearest_foot and bounds.has_point(point):
			picked = entry
			nearest_foot = foot.y
	return picked if picked != null else pick_tower(siege, point)


## A pennon on its pole at [param tip], waving (a CanvasLoop of about 1.2 s): its cloth is a
## pose of two draws, all of a loop's poses cached (CanvasLoop gives the same poses each time).
static func pennon(
	canvas: Node2D, tip: Vector2, tick: int, heraldry: int, phase: int, light: Color
) -> void:
	tip -= Vector2(0, 24)
	canvas.draw_line(tip + Vector2(1, 26), tip, Color("655040"), 2.2, true)
	canvas.draw_circle(tip, 2, Color("eac881"))
	var place := Transform2D(0.0, tip + Vector2(0, 3))
	if not CanvasLoop.record:
		_draw_cloth(canvas, place, _cloth(tick, heraldry, phase, light))
		return
	var key := hash([heraldry, phase, light])
	if not _cloths.has(key):
		if _cloths.size() > CLOTH_CACHE:
			_cloths.clear()
		var poses: Array[Array] = []
		for frame in PENNON_FRAMES:
			poses.append(_cloth(frame * PENNON_PERIOD / PENNON_FRAMES, heraldry, phase, light))
		_cloths[key] = poses
	var loop: Array[Array] = _cloths[key]
	for frame in PENNON_FRAMES:
		CanvasLoop.slice(canvas, tick, PENNON_PERIOD, PENNON_FRAMES, frame)
		_draw_cloth(canvas, place, loop[frame])
	canvas.draw_end_animation()


static func _draw_cloth(canvas: Node2D, place: Transform2D, cloth: Array) -> void:
	var points: PackedVector2Array = cloth[0]
	var colors: PackedColorArray = cloth[1]
	var trim: PackedVector2Array = cloth[2]
	var edge: Color = cloth[3]
	var item := canvas.get_canvas_item()
	RenderingServer.canvas_item_add_triangle_array(item, _quad_order, place * points, colors)
	canvas.draw_polyline(place * trim, edge, 1.5, true)


## A pennon's cloth at [param tick] from its seam: the eight quads' corners and flat colours,
## the trim line and its colour.
static func _cloth(tick: float, heraldry: int, phase: int, light: Color) -> Array:
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	var trim := PackedVector2Array([Vector2(0, 12.0 * .65)])
	var last := Vector2.ZERO
	var last_height := 12.0
	for i in range(1, 9):
		var u := i / 8.0
		var wave := sin(tick * 0.26 + phase * 1.3 - u * 6.4)
		var next := Vector2(u * 36, u * (wave * 4.2 + 1.8))
		var height := lerpf(12.0, 0.6, u)
		var cloth := Heraldry.BANNER[heraldry].lightened(0.15 + wave * 0.12) * Color(light, 1.0)
		points.append_array([last, next, next + Vector2(0, height), last + Vector2(0, last_height)])
		colors.append_array([cloth, cloth, cloth, cloth])
		trim.append(next + Vector2(0, height * .65))
		last = next
		last_height = height
	return [points, colors, trim, Heraldry.TRIM[heraldry] * Color(light, 1.0)]


static func _cloth_quads() -> PackedInt32Array:
	var quads := PackedInt32Array()
	for i in 8:
		quads.append_array([i * 4, i * 4 + 1, i * 4 + 2, i * 4, i * 4 + 2, i * 4 + 3])
	return quads


static func draw_magazine(canvas: Node2D, siege: SiegeBattle, foot: Vector2, rank: int) -> void:
	var maximum := roundi(siege.catalog.number("powder_hp"))
	var damage := StructureDamageArt.stage(siege.powder_hp, maximum)
	magazine(canvas, foot, siege.powder_hp > 0, rank, damage)


static func magazine(
	canvas: Node2D,
	foot: Vector2,
	intact: bool,
	rank: int = 1,
	damage := StructureDamageArt.Stage.INTACT
) -> void:
	var texture := CitadelBuildings.plot_texture("warehouse", rank)
	var replacement := CitadelBuildings.damage_picture(texture, damage)
	if replacement != null or intact:
		CitadelBuildings.paint(
			canvas, replacement if replacement != null else texture, foot, magazine_width(texture)
		)
	else:
		stamp(canvas, BURNT_MAGAZINE, foot)


## The magazine stands narrower than a courtyard plot; its upgrade grows as a plot's would.
static func magazine_width(texture: Texture2D) -> float:
	if texture == CitadelBuildings.STORE:
		return MAGAZINE_WIDTH
	var plot := CitadelBuildings.plot_width("warehouse")
	return MAGAZINE_WIDTH * CitadelBuildings.upgraded_width("warehouse") / plot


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


static func stone_chips(canvas: Node2D, point: Vector2, age: int, bearing := 1.0) -> void:
	if age < 0 or age > 9:
		return
	var t := age / 9.0
	for i in 8:
		var vx := 5.0 + fmod(i * 13.6, 31.0)
		var vy := 12.0 + fmod(i * 8.7, 29.0)
		var pos := point + Vector2(vx * t * bearing, -vy * t + 28.0 * t * t + i % 3)
		var dust := Color(0.82, 0.74, 0.57, (1.0 - t) * 0.52)
		canvas.draw_circle(pos, 2.0 + 4.0 * t, dust)
		canvas.draw_line(
			pos, pos + Vector2(2.4 * bearing, -2), Color(0.36, 0.30, 0.23, 1.0 - t), 1.8, true
		)
