extends TestCase
## The woods (CountrysideWilds): stands of different trees that the ground shader paints in the
## same places, open glades with something to see in them, and a layout that repeats.

const SHADER := "res://src/view/art/stonewatch_ground.gdshader"


func _plan(scene: String) -> CountrysideLayout.Plan:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field(true, true))
	siege.fortress.reshape(db.siege, 1)
	return CountrysideLayout.compose(siege.fortress, "plain", CountryScene.named(scene))


func test_every_kind_of_wood_has_its_trees_and_its_tile() -> void:
	for woods in CountrysideWilds.STANDS:
		for stand: Array in CountrysideWilds.STANDS[woods]:
			for kind: String in stand:
				assert_false(EnvironmentKit.cells("trees", kind).is_empty(), kind)
	for woods in CountrysideWilds.TILES:
		assert_eq(CountrysideWilds.TILES[woods].size(), 2)
		for tile: String in CountrysideWilds.TILES[woods]:
			assert_true(StonewatchGround.WOODS.has(tile), tile)
	for sight in CountrysideWilds.STORIES + CountrysideWilds.SIGHTS:
		if sight != "pool":
			assert_false(EnvironmentKit.cells("wilds", sight).is_empty(), sight)


func test_the_edge_of_the_woods_has_several_kinds_of_trees() -> void:
	var plan := _plan("watch_ford")
	var scene := CountryScene.named("watch_ford")
	var seen: Dictionary[String, bool] = {}
	for x in range(-1000, 4000, 50):
		seen[str(CountrysideWilds.stand(plan, scene, Vector2(x, -500)))] = true
	assert_eq(seen.size(), 3, "oak, conifer and birch stands")
	assert_true(CountrysideWilds.mixed(plan, scene))


func test_glades_are_open_and_show_what_stands_in_them() -> void:
	for id in CountryScene.ids():
		var plan := _plan(id)
		assert_true(plan.glades.size() <= CountrysideWilds.MOST_GLADES, id)
		for g in plan.glades:
			var middle := Vector2(g.x, g.y)
			assert_true(CountryGround.woods_at(plan, middle) < 0.0, "%s: an open glade" % id)
			for item in plan.items:
				var off := item.foot - middle
				if item.sheet == "trees" and absf(off.x) < 40.0 and off.y > 0.0 and off.y < 60.0:
					fail("%s: a tree hides the glade at %s" % [id, middle])
					return


func test_the_same_woods_every_time() -> void:
	var one := _plan("linden_gate")
	var two := _plan("linden_gate")
	assert_eq(one.glades, two.glades)
	assert_eq(one.items.size(), two.items.size())


## company() and glade_reach() are written twice: the trees and the painted canopy must agree.
func test_the_shader_paints_the_same_stands() -> void:
	var code := FileAccess.get_file_as_string(SHADER)
	for part: String in [
		"0.62 * sin(p.x * 0.0027 + woods_turn)",
		"0.5 * sin(p.y * 0.0063 - p.x * 0.0013 + woods_turn * 2.3)",
		"0.13 * sin(turn * 3.0 + g.x) + 0.08 * sin(turn * 5.0 + g.y)"
	]:
		assert_true(part in code, part)
	assert_true("glades[%d]" % CountrysideWilds.MOST_GLADES in code)
