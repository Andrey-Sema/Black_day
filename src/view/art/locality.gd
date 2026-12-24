class_name Locality
extends RefCounted
## The planned country round a castle (data/localities.json, drawn as a map with a legend in
## docs/art/localities by tools/art/localities.py): farm roads, closes, homesteads, groves and
## the pond stand where the map has them, clear of the castle's own ground. The two village
## rows (CountrysideVillage) stand along its roads. Points are field px from the court's middle.

const PATH: String = "res://data/localities.json"
## How much farther out than on a field without a castle the village rows stand (projected px,
## north and south): past the swollen side walls.
const OUTSKIRTS := Vector2(490.0, 462.0)
## Ground the swollen side walls of a castle take (field px from the court, half width and reach).
const YARDS := Vector2(840.0, 1545.0)
const ROAD: float = 20.0
const BRIDGE: float = 1.2
## Open ground between a field's far hedge and the woods (projected px).
const FIELD_MARGIN: float = 46.0
## The crowns of the southern woods rise toward the fields.
const SOUTH_MARGIN: float = 104.0
## One tree a grove for this much ground (projected px squared).
const TREE_ROOM: float = 2300.0
const WOODS: Dictionary[String, Array] = {
	"oak": ["oak", "oak", "beech"],
	"beech": ["beech", "beech", "oak"],
	"birch": ["birch", "birch", "pine"],
	"linden": ["beech", "poplar", "beech"],
	"willow": ["willow", "willow", "poplar"],
	"dead": ["charred", "dead", "charred"],
}
const SCATTERED: Array[String] = ["bush", "bush", "boulder", "stump"]

static var _data: Dictionary = {}

var _row: Dictionary
var _middle: Vector2
var _depth: float


## The locality of [param scene] when [param wall] is a castle of the campaign, else null.
static func of(scene: CountryScene, wall: SiegeFortress) -> Locality:
	if wall.ring == null or wall.ring.shape_id == 0:
		return null
	if _data.is_empty():
		var raw: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(PATH))
		_data = raw if raw is Dictionary else {"_doc": ""}
	var row: Variant = _data.get(scene.id)
	if not row is Dictionary:
		return null
	var place := Locality.new()
	place._row = row
	place._middle = Vector2(wall.ring.courtyard.get_center().x, wall.bounds.get_center().y)
	place._depth = wall.bounds.size.y * 0.5
	return place


## Before anything else is laid out: the woods stand back, the village rows move out, the
## outer yards and the roads are kept clear.
func reserve(plan: CountrysideLayout.Plan) -> void:
	var forest: Array = _row["forest"]
	plan.forest_depth.x = DataConvert.to_float(forest[0])
	plan.forest_depth.y = DataConvert.to_float(forest[1])
	plan.outskirts = OUTSKIRTS
	plan.wild_depth = 1.0
	for side: float in [-1.0, 1.0]:
		var near := _middle.y + side * _depth
		var far := _middle.y + side * YARDS.y
		var yard := Rect2(_middle.x - YARDS.x, minf(near, far), YARDS.x * 2.0, absf(far - near))
		plan.reserved.append(BattleSpace.PROJECTION * yard)
	_clear_fields(plan)
	for line: Array in _row["roads"]:
		for i in line.size() - 1:
			plan.roads.append(CastleWays.Way.new(_point(line[i]), _point(line[i + 1]), ROAD, false))
	var pond: Array = _row["pond"]
	if pond.is_empty():
		plan.brook = Vector4.ZERO
	else:
		var at := _point(pond)
		var past := (_middle.y - _depth - at.y) * BattleSpace.DEPTH
		plan.brook = Vector4(1.0, at.x, past, 15.0)


## The woods' edge wavers: where one of its spurs would lie over a field, they stand back.
func _clear_fields(plan: CountrysideLayout.Plan) -> void:
	for field: Dictionary in _row["fields"]:
		var centre := BattleSpace.project(_point(field["at"]))
		var half := BattleSpace.project(_vector(field["size"])) * 0.5
		var north := centre.y < plan.field.get_center().y
		var y := centre.y + half.y * (-1.0 if north else 1.0)
		var out := plan.field.position.y - y if north else y - plan.field.end.y
		for share: float in [-1.0, -0.5, 0.0, 0.5, 1.0]:
			var x := centre.x + half.x * share
			var edge := CountrysideLayout.forest_edge(plan, x, 0 if north else 1)
			var short := out + (FIELD_MARGIN if north else SOUTH_MARGIN) - edge
			if short > 0.0 and north:
				plan.forest_depth.x += short
			elif short > 0.0:
				plan.forest_depth.y += short


func lay(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, front: Vector4, scene: CountryScene
) -> void:
	for field: Dictionary in _row["fields"]:
		var centre := BattleSpace.project(_point(field["at"]))
		var size := BattleSpace.project(_vector(field["size"]))
		CountrysideLayout._parcel(plan, rng, centre, size, str(field["crop"]), 0.3)
		CountrysideLayout._hedge_round(
			plan, rng, centre, size, centre.y < plan.field.position.y, scene
		)
	for piece: Dictionary in _row["sets"]:
		var at := BattleSpace.project(_point(piece["at"]))
		var kind := str(piece["kind"])
		var name := kind if at.y < plan.field.position.y else kind + " south"
		plan.anchors[name] = at
		if not plan.anchors.has(kind):
			plan.anchors[kind] = at
		CountrysideSets.lay(plan, rng, kind, at, front, scene)
	_bridge(plan)
	for wood: Dictionary in _row["woods"]:
		_grove(plan, rng, wood, scene)


## Where the northern road crosses the brook that feeds the pond.
func _bridge(plan: CountrysideLayout.Plan) -> void:
	if plan.brook.x < 0.5:
		return
	for road in plan.roads:
		if road.from.y < _middle.y and road.from.x <= plan.brook.y and road.to.x > plan.brook.y:
			var share := inverse_lerp(road.from.x, road.to.x, plan.brook.y)
			var at := BattleSpace.project(road.from.lerp(road.to, share))
			CountrysideSets._building(plan, "bridge", at + Vector2(0.0, 14.0), BRIDGE)
			plan.anchors["bridge"] = at


func _grove(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, wood: Dictionary, scene: CountryScene
) -> void:
	var middle := BattleSpace.project(_point(wood["at"]))
	var half := BattleSpace.project(_vector(wood["size"]))
	var kinds: Array[String] = []
	for kind: String in WOODS[str(wood["kind"])]:
		var turned := kind + "_autumn"
		var autumn := (
			scene.season == "autumn" and not EnvironmentKit.cells("trees", turned).is_empty()
		)
		kinds.append(turned if autumn else kind)
	for i in ceili(PI * half.x * half.y / TREE_ROOM):
		# Thick in the middle, ragged at the edge.
		var reach := sqrt(rng.randf()) * rng.randf_range(0.8, 1.1)
		var spot := middle + half * reach * Vector2.from_angle(rng.randf() * TAU)
		if CastleWays.distance(plan.roads, spot / Vector2(1.0, BattleSpace.DEPTH)) < 20.0:
			continue
		if i % 6 == 5:
			var prop := SCATTERED[rng.randi() % SCATTERED.size()]
			CountrysideSets._small(plan, rng, prop, spot)
		else:
			CountrysideSets._tree(plan, rng, spot, kinds, rng.randf_range(0.85, 1.1))


func _point(raw: Variant) -> Vector2:
	return _middle + _vector(raw)


static func _vector(raw: Variant) -> Vector2:
	var pair: Array = raw
	return Vector2(DataConvert.to_float(pair[0]), DataConvert.to_float(pair[1]))
