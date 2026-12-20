extends TestCase

const PILOTS: Dictionary[String, CountryScene.Landform] = {
	"watch_ford": CountryScene.Landform.WATER,
	"pale_bridge": CountryScene.Landform.WATER,
	"reed_tower": CountryScene.Landform.WATER,
	"salt_road": CountryScene.Landform.WORKS,
	"iron_chapel": CountryScene.Landform.WORKS,
	"bellfoundry": CountryScene.Landform.WORKS,
	"ridge_pass": CountryScene.Landform.SLOPE,
	"linden_gate": CountryScene.Landform.GROVE,
	"oak_barrier": CountryScene.Landform.GROVE,
}


func test_landforms_apply_to_exact_nine_act_one_battles_only() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field())
	var world_bounds := siege.fortress.bounds
	var field := BattleSpace.PROJECTION * world_bounds
	var camera := Rect2(0, -250, 1920, 1080)
	var signatures: Array[Vector3] = []
	var ground := StonewatchGround.new()
	ground._ready()
	var shader := ground.material as ShaderMaterial
	for id: String in PILOTS:
		var scene := CountryScene.named(id)
		ground.render(camera, siege, 0.0, "plain", id)
		assert_eq(shader.get_shader_parameter("landform"), int(PILOTS[id]), id)
		assert_eq(shader.get_shader_parameter("landform_turf"), scene.landform_turf, id)
		var site: Vector2 = shader.get_shader_parameter("landform_origin")
		assert_true(not field.has_point(site) and site != Vector2.ZERO, id)
		assert_true(scene.landform_strength > 0.0 and scene.landform_woodline > 1.0, id)
		assert_true(not scene.hay_meadow and not signatures.has(scene.landform_turf), id)
		signatures.append(scene.landform_turf)
		assert_eq(siege.fortress.bounds, world_bounds, id)
	for id: String in CountryScene.ids():
		if id not in PILOTS:
			assert_eq(CountryScene.named(id).landform, CountryScene.Landform.ORIGINAL, id)
	for id: String in ["raven_keep", "white_mill", "cinder_yard", "ash_citadel", ""]:
		ground.render(camera, siege, 0.0, "plain", id)
		assert_eq(shader.get_shader_parameter("landform"), 0, id)
		assert_eq(shader.get_shader_parameter("landform_origin"), Vector2.ZERO, id)
		assert_eq(shader.get_shader_parameter("landform_turf"), Vector3.ONE, id)
	ground.free()
