extends TestCase
## The planned country round the castles (data/localities.json, tools/art/localities.py): laid
## out where its map has it, clear of the castle, its outer yards and the battlefield.

const LARGEST: int = 6

var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func _scenes() -> Dictionary[String, int]:
	var found: Dictionary[String, int] = {}
	for id: String in _db.story.nodes:
		var node: Dictionary = _db.story.nodes[id]
		var castle := DataConvert.to_int(node.get("castle"))
		if castle > 0:
			found[id] = castle
	return found


func _wall(castle: int) -> SiegeFortress:
	var siege := SiegeBattle.new(_db.siege, _db.siege.march_field(true, true))
	siege.fortress.reshape(_db.siege, castle)
	return siege.fortress


func test_every_castle_of_the_campaign_has_a_planned_locality() -> void:
	var scenes := _scenes()
	assert_eq(scenes.size(), 11 + _db.story.strategic_sieges.size())
	for id in _db.story.strategic_sieges:
		assert_eq(CountryScene.named(id).id, CountryScene.named(StoryCatalog.LEGACY_WOYENS).id)
		assert_eq(scenes.get(id), scenes.get(StoryCatalog.LEGACY_WOYENS))
	for id in scenes:
		var place := Locality.of(CountryScene.named(id), _wall(scenes[id]))
		assert_true(place != null, id)
	assert_true(Locality.of(CountryScene.named("default"), _wall(1)) == null, "no map, no plan")


func test_the_country_keeps_off_the_castle_and_fits_the_ground_shader() -> void:
	var scenes := _scenes()
	for id in scenes:
		var wall := _wall(scenes[id])
		var plan := CountrysideLayout.compose(
			wall, "plain", CountryScene.named(id), Vector4.ZERO, LARGEST
		)
		assert_true(plan.parcels.size() <= CountrysideLayout.MAX_PARCELS, id)
		var ways := CastleWays.of(wall, wall.ring.courtyard.get_center()).size() + plan.roads.size()
		assert_true(ways <= CastleWays.MOST, "%s has %d roads" % [id, ways])
		assert_false(plan.items.is_empty(), id)
		var middle := wall.ring.courtyard.get_center().x
		for side: float in [-1.0, 1.0]:
			var edge := plan.field.get_center().y + side * plan.field.size.y * 0.5
			var yard := Rect2(middle - 600.0, edge, 1200.0, 0.0).expand(
				Vector2(middle, edge + side * 270.0)
			)
			for item in plan.items:
				if yard.has_point(item.foot):
					fail("%s: %s %s stands in an outer yard" % [id, item.sheet, item.foot])
					return
		# The eastern and western woods lean over the field's edge.
		for item in plan.items:
			if plan.field.grow_individual(-260.0, -24.0, -260.0, -24.0).has_point(item.foot):
				fail("%s: %s %s stands on the battlefield" % [id, item.sheet, item.foot])
				return


func test_the_same_map_is_laid_out_alike_every_time() -> void:
	var wall := _wall(4)
	var scene := CountryScene.named("linden_gate")
	var first := CountrysideLayout.compose(wall, "plain", scene)
	var again := CountrysideLayout.compose(wall, "plain", scene)
	assert_eq(first.items.size(), again.items.size())
	assert_eq(first.parcels, again.parcels)
