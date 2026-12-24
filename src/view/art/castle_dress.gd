class_name CastleDress
extends RefCounted
## The towers that make the keep's ring a castle: one design per campaign act
## (tools/art/bake_castle.py, assets/art/fortress/castle/castles.json). Corner towers stand on
## the ring's four corners (the far ones with the gate the walk ends at baked in), flanking
## towers along the rear curtain
## (and the side ones if a design asks: `sides`, none since the playtest), clear of the gates,
## the postern and the garrison's own towers. The current simulation shares their anchors
## and health. Old replays preserve their original visual placement.

## What one [method paint] call draws: every tower, or only the flanks or the corners (the far
## corners go over the ring's corner closures, which are drawn after the far flanks).
enum Part { ALL, FLANKS, CORNERS }

const INDEX_PATH: String = RingTurretLayout.INDEX_PATH
const ACTS: int = RingTurretLayout.ACTS
## The ring's corners in SiegeRing.corners order and their outward diagonals.
const CORNER_CELLS: Array[String] = RingTurretLayout.CORNER_CELLS
const CORNER_OUT: Array[Vector2] = RingTurretLayout.CORNER_OUT
## Atlas px per screen px (as the ramparts atlas).
const ATLAS_SCALE: float = 2.0
## How close (field px along the curtain) a flanking tower may come to a gate's or the
## postern's centre, and (screen px) to the foot of a tower the garrison built.
const GATE_CLEARANCE: float = RingTurretLayout.GATE_CLEARANCE
const TOWER_CLEARANCE: float = 64.0

## The act whose castle the landscape draws now (0: the first act's); set around a draw
## by LandscapeLayer, as WallGrowth.bare.
static var act: int = 0
static var _designs: Dictionary[int, Design] = {}


class Design:
	var act_id: int
	var name: String = ""
	var atlas: Texture2D
	var rects: Dictionary[String, Rect2] = {}
	var feet: Dictionary[String, Vector2] = {}
	var finials: Dictionary[String, Vector2] = {}
	## How far a corner tower's body reaches south of its foot (field px).
	var fronts: Dictionary[String, float] = {}
	var sides: int = 0
	var rear: int = 0
	var corner_reach: float = 0.0
	var flank_reach: float = 0.0


## The design of [param for_act] (an act outside 1..ACTS gets the first act's).
static func design(for_act: int) -> Design:
	var key := RingTurretLayout.act_key(for_act)
	if _designs.has(key):
		return _designs[key]
	var result := Design.new()
	result.act_id = key
	var entry := RingTurretLayout.entry(key)
	result.name = str(entry.get("name", ""))
	var path := INDEX_PATH.get_base_dir().path_join(str(entry.get("atlas", "")))
	if ResourceLoader.exists(path, "Texture2D"):
		result.atlas = load(path) as Texture2D
	result.sides = DataConvert.to_int(entry.get("sides"), 0)
	result.rear = DataConvert.to_int(entry.get("rear"), 0)
	result.corner_reach = DataConvert.to_float(entry.get("corner_reach"), 0.0)
	result.flank_reach = DataConvert.to_float(entry.get("flank_reach"), 0.0)
	var cells: Dictionary = entry.get("cells", {})
	for cell: String in cells:
		var row: Dictionary = cells[cell]
		var rect: Array = row.get("rect", [0, 0, 0, 0])
		var foot: Array = row.get("foot", [0, 0])
		var finial: Array = row.get("finial", [0, 0])
		result.rects[cell] = Rect2(
			DataConvert.to_float(rect[0]),
			DataConvert.to_float(rect[1]),
			DataConvert.to_float(rect[2]),
			DataConvert.to_float(rect[3])
		)
		result.feet[cell] = Vector2(DataConvert.to_float(foot[0]), DataConvert.to_float(foot[1]))
		result.finials[cell] = Vector2(
			DataConvert.to_float(finial[0]), DataConvert.to_float(finial[1])
		)
		if row.has("front"):
			result.fronts[cell] = DataConvert.to_float(row["front"])

	_designs[key] = result
	return result


## Where the towers of [param plan] stand round the ring of [param siege] (none on a single
## wall). [param postern] is the north postern's ground point, if the scene has one.
static func placements(
	siege: SiegeBattle, plan: Design, postern := Vector2.INF
) -> Array[RingTurretLayout.Placed]:
	var ring := siege.fortress.ring
	if (
		siege.ring_turrets != null
		and plan.sides == 0
		and (plan.rear == 0 or not ring.bastion_blocks.is_empty())
	):
		return siege.ring_turrets.corner_art  # no per-draw placement objects in story castles
	var placed := RingTurretLayout.positions(siege.fortress, plan.act_id, postern)
	var built := _built_feet(siege)
	var visible: Array[RingTurretLayout.Placed] = []
	for row in placed:
		if row.pennon or _clear(row.ground, built):
			visible.append(row)
	return visible


## Picking uses the authored tower and gatehouse silhouettes, not the adjacent wall target.
static func pick_turret(siege: SiegeBattle, point: Vector2) -> SiegeTower:
	var ring := siege.ring_turrets
	if ring == null:
		return null
	for row in ring.plan:
		var tower := ring.towers[row.phase]
		if tower.ring_masked:
			continue
		var foot := BattleSpace.project(row.ground)
		var whole := CastleArt.of(siege.fortress)
		if whole != null:
			if whole.tower_area(siege.fortress, row).has_point(point):
				return tower
			continue
		if tower.hp == 0:
			if foot.distance_squared_to(point) <= 22.0 * 22.0:
				return tower
			continue
		if _turret_body(siege, row, foot).has_point(point):
			return tower
	return null


static func _turret_body(siege: SiegeBattle, row: RingTurretLayout.Placed, foot: Vector2) -> Rect2:
	if row.pennon:
		var plan := design(siege.ring_turrets.act_id)
		if plan.rects.has(row.cell):
			var size := plan.rects[row.cell].size / ATLAS_SCALE
			var origin := foot - plan.feet[row.cell] / ATLAS_SCALE
			# Exclude the transparent gutters in the baked cell.
			return Rect2(origin + size * Vector2(0.12, 0.1), size * Vector2(0.76, 0.8))
		return Rect2(foot - Vector2(28, 100), Vector2(56, 100))
	var gate := siege.fortress.segment(row.section)
	var stamp := BattleSpace.project(siege.fortress.center(gate)) - MarchFortress.FOOT
	var west := row.outward.x < 0.0
	var seam := GatehouseTurretArt.REAR_SEAM if west else GatehouseTurretArt.FRONT_SEAM
	var width := seam if west else MarchFortress.CELL.x - seam
	var left := stamp.x if west else stamp.x + seam
	return Rect2(Vector2(left + 8.0, stamp.y + 14.0), Vector2(width - 16.0, 138.0))


static func mark_ruins(canvas: Node2D, turrets: RingTurrets) -> void:
	if turrets == null:
		return
	for tower in turrets.towers:
		if tower.hp > 0 or tower.ring_masked:
			continue
		var foot := BattleSpace.project(tower.ground)
		var mark := PackedVector2Array(
			[
				foot + Vector2(-16, 0),
				foot + Vector2(0, -10),
				foot + Vector2(16, 0),
				foot + Vector2(0, 10)
			]
		)
		canvas.draw_colored_polygon(mark, Color(0.16, 0.10, 0.06, 0.9))
		mark.append(mark[0])
		canvas.draw_polyline(mark, Color("c89b56"), 2.0, true)
		canvas.draw_line(foot + Vector2(-5, -3), foot + Vector2(5, 3), Color("c89b56"), 2.0)
		canvas.draw_line(foot + Vector2(-5, 3), foot + Vector2(5, -3), Color("c89b56"), 2.0)


static func _built_feet(siege: SiegeBattle) -> Array[Vector2]:
	var feet: Array[Vector2] = []
	for tower: SiegeTower in siege.towers.values():
		feet.append(MarchFortress.tower_foot(siege, tower.site))
	return feet


static func _clear(at: Vector2, built: Array[Vector2]) -> bool:
	var foot := BattleSpace.project(at)
	for other in built:
		if foot.distance_to(other) < TOWER_CLEARANCE:
			return false
	return true


## Paints the towers on the far side ([param near] false: north and rear) or the near side
## (south corners and flanks) of the ring, where the curtain beside them still stands;
## [param part] narrows it to the flanks or the corners.
static func paint(
	canvas: Node2D,
	siege: SiegeBattle,
	near: bool,
	tick: int,
	heraldry: int,
	light: Color,
	postern := Vector2.INF,
	part := Part.ALL
) -> void:
	var wall := siege.fortress
	if wall.ring == null:
		return
	var plan := design(siege.ring_turrets.act_id if siege.ring_turrets != null else act)
	if plan.atlas == null:
		return
	var middle := wall.bounds.get_center().y
	var tint := MarchFortress.stone_tint(light)
	for tower in placements(siege, plan, postern):
		var south := tower.ground.y > middle and tower.cell != "w"
		if south != near or not plan.rects.has(tower.cell):
			continue
		var corner := tower.cell in CORNER_CELLS
		if (part == Part.FLANKS and corner) or (part == Part.CORNERS and not corner):
			continue
		var rect := plan.rects[tower.cell]
		var foot := BattleSpace.project(tower.ground)
		var origin := foot - plan.feet[tower.cell] / ATLAS_SCALE
		if siege.ring_turrets != null and tower.pennon:
			if siege.ring_turrets.towers[tower.phase].ring_masked:
				continue
		var stage := _damage_stage(siege, tower)
		var key := "towers/castle_%d" % plan.act_id
		var picture := StructureDamageArt.texture(key, stage, plan.atlas.get_size())
		if picture == null and not _stands(siege, tower):
			continue
		var destination := Rect2(origin, rect.size / ATLAS_SCALE)
		var atlas := plan.atlas if picture == null else picture
		canvas.draw_texture_rect_region(atlas, destination, rect, tint)
		if stage == StructureDamageArt.Stage.RUIN:
			continue
		if siege.ring_turrets != null and corner:
			_health_bar(canvas, siege, tower, origin, rect.size / ATLAS_SCALE)
		if tower.pennon and (picture == null or stage != StructureDamageArt.Stage.HEAVY):
			MarchFortress.pennon(
				canvas,
				foot + plan.finials[tower.cell] + Vector2(0.0, 24.0),
				tick,
				heraldry,
				40 + tower.phase,
				light
			)


static func _damage_stage(
	siege: SiegeBattle, placed: RingTurretLayout.Placed
) -> StructureDamageArt.Stage:
	if siege.ring_turrets != null and placed.pennon:
		var turret := siege.ring_turrets.towers[placed.phase]
		return StructureDamageArt.stage(turret.hp, turret.max_hp(siege.catalog))
	var section := siege.fortress.segment(placed.section)
	if section != null and not section.dismantled:
		return StructureDamageArt.stage(section.hp, section.max_hp)
	return StructureDamageArt.Stage.INTACT


static func _health_bar(
	canvas: Node2D,
	siege: SiegeBattle,
	placed: RingTurretLayout.Placed,
	origin: Vector2,
	size: Vector2
) -> void:
	var tower := siege.ring_turrets.towers[placed.phase]
	var max_health := tower.max_hp(siege.catalog)
	var at := origin + Vector2(size.x * 0.5 - 16.0, size.y * 0.22)
	var bar := func(on: Node2D) -> void:
		if tower.hp >= max_health:
			return
		on.draw_rect(Rect2(at - Vector2.ONE, Vector2(34.0, 5.0)), Color(0.12, 0.08, 0.05, 0.95))
		on.draw_rect(
			Rect2(at, Vector2(32.0 * tower.hp / float(max_health), 3.0)), Color(0.82, 0.64, 0.34)
		)
	SiegeView.health_bar(canvas, bar)


## Where the curtain running down the screen from the far corner [param index] (0 north-east,
## 1 north-west) comes out of its tower (field y), or INF if no tower stands there.
static func front_line(siege: SiegeBattle, index: int) -> float:
	var wall := siege.fortress
	if wall.ring == null:
		return INF
	var plan := design(siege.ring_turrets.act_id if siege.ring_turrets != null else act)
	var cell := CORNER_CELLS[index]
	if plan.atlas == null or not plan.fronts.has(cell):
		return INF
	if siege.ring_turrets != null:
		if not siege.ring_turrets.stands(index):
			return INF
	elif not MarchFortress.corner_stands(wall, wall.ring.corners[index]):
		return INF
	var ground := wall.ring.corners[index] + CORNER_OUT[index] * plan.corner_reach
	return ground.y + plan.fronts[cell]


## A tower stands while the curtain it is built into stands (a corner: either curtain).
static func _stands(siege: SiegeBattle, tower: RingTurretLayout.Placed) -> bool:
	if siege.ring_turrets != null and tower.pennon:
		return siege.ring_turrets.stands(tower.phase)
	var wall := siege.fortress
	var ring := wall.ring
	var probe := tower.ground
	match tower.cell:
		"n":
			probe.y = ring.north_y
		"s":
			probe.y = ring.south_y
		"w":
			probe.x = ring.rear_x
		_:
			var index := CORNER_CELLS.find(tower.cell)
			return MarchFortress.corner_stands(wall, ring.corners[index])
	for piece in ring.pieces:
		if ring.rect(piece).has_point(probe):
			return piece.hp > 0 and not piece.dismantled
	return true
