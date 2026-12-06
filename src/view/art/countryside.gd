class_name Countryside
extends Node2D
## The scenery around a siege field: kit props laid out by CountrysideLayout, drawn once per
## layout (they do not move), with a CountryLife child for everything that does. The crop
## parcels and the woods themselves are painted by the ground shader from the same plan.

var plan: CountrysideLayout.Plan
var life := CountryLife.new()
## The villagers of the keep's village (CountrysideVillage), drawn before the smoke.
var villagers := VillageLife.new()
## Birds on the open field and the season's drift in the air (FieldLife).
var field_life := FieldLife.new()
var _key: String = ""
## The small details (tufts, pebbles), drawn behind the props and left out of the season's cap.
var _details := Details.new()


class Details:
	extends Node2D
	var country: Countryside

	func _draw() -> void:
		if country.plan == null:
			return
		for item in country.plan.details:
			var sheet := EnvironmentKit.sheet(item.sheet)
			if sheet != null:
				EnvironmentKit.stamp(self, sheet, item.cell, item.foot, item.size, item.tint)


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_details.country = self
	_details.show_behind_parent = true
	add_child(_details)
	add_child(villagers)
	add_child(life)
	add_child(field_life)


## Lays out the countryside of [param scene_id] round [param wall] once; returns whether it
## changed (the ground shader then takes the new parcels). [param moat] is the river or hill
## of the fortress layout (FrontArt.moat_for), [param court] the courtyard's point and
## [param village] the keep's house level (x) and whether a raid plundered the village (y 1).
func set_scene(
	wall: SiegeFortress,
	terrain: String,
	scene_id: String,
	moat := Vector4.ZERO,
	court := Vector2.INF,
	village := Vector2i(1, 0),
	field := Rect2()
) -> bool:
	var key := (
		"%s|%s|%s|%s|%s|%s|%s|%s"
		% [scene_id, terrain, wall.bounds, wall.gate_index, moat, court, village, field]
	)
	if key == _key and plan != null:
		return false
	_key = key
	var scene := CountryScene.named(scene_id)
	plan = CountrysideLayout.compose(wall, terrain, scene, moat, village.x, village.y != 0, field)
	material = SeasonCap.material(scene.season)
	_details.queue_redraw()
	if court.is_finite():
		CountrysideDetails.courtyard(plan, scene, court, wall.x)
	life.take(plan)
	villagers.take(plan.village)
	field_life.take(plan.field, castle_area(wall, plan.field), scene.season, absi(hash(scene_id)))
	queue_redraw()
	return true


## The castle within its walls (projected): its ring, or everything behind a lone front wall.
static func castle_area(wall: SiegeFortress, field: Rect2) -> Rect2:
	if wall.ring != null:
		var ring := wall.ring
		var inside := Rect2(
			ring.rear_x, ring.north_y, wall.x - ring.rear_x, ring.south_y - ring.north_y
		)
		return BattleSpace.PROJECTION * inside
	var far := field.grow(4000.0)
	return Rect2(far.position, Vector2(wall.x - far.position.x, far.size.y))


func clear() -> void:
	_key = ""
	plan = null
	material = null
	_details.queue_redraw()
	life.take(null)
	villagers.take(null)
	field_life.clear()
	queue_redraw()


func _draw() -> void:
	if plan == null:
		return
	for item in plan.items:
		if item.life == "bob" or item.size <= 0.0 or item.cell < 0:
			continue  # boats rock on the water in CountryLife; cell -1 carries a moving part
		var entry := EnvironmentKit.sheet(item.sheet)
		if entry != null:
			EnvironmentKit.stamp(self, entry, item.cell, item.foot, item.size, item.tint)
