extends TestCase
## The painted townsfolk (TownsfolkArt, tools/art/bake_townsfolk.py): twelve people in five
## colourways each, every sheet eight frames by six poses, and the loads they carry.


func test_every_person_has_five_painted_colourways() -> void:
	assert_eq(TownsfolkArt.TOP.size(), TownsfolkArt.MODELS)
	assert_eq(TownsfolkArt.MEETS.size(), TownsfolkArt.MODELS)
	var sheet_size := Vector2i(
		roundi(TownsfolkArt.CELL.x) * TownsfolkArt.FRAMES,
		roundi(TownsfolkArt.CELL.y) * TownsfolkArt.Pose.size()
	)
	for variant in TownsfolkArt.VARIANTS:
		var sheet := TownsfolkArt.painted(variant)
		assert_true(sheet != null, "variant %d is painted" % variant)
		if sheet != null:
			assert_eq(Vector2i(sheet.get_size()), sheet_size, "variant %d" % variant)
	var loads: Texture2D = load(TownsfolkArt.LOADS)
	assert_eq(Vector2i(loads.get_size()), Vector2i(roundi(TownsfolkArt.CELL.x) * 3, 162))


func test_workers_wear_work_clothes_and_the_town_meets_everyone() -> void:
	var dice := RandomNumberGenerator.new()
	dice.seed = 7
	for i in 200:
		var variant := TownsfolkArt.pick(dice, true)
		assert_true(variant / TownsfolkArt.COLOURWAYS in TownsfolkArt.WORKERS, str(variant))
	var models: Dictionary[int, int] = {}
	var colours: Dictionary[int, bool] = {}
	for i in 3000:
		var variant := TownsfolkArt.pick(dice, false)
		assert_true(variant >= 0 and variant < TownsfolkArt.VARIANTS, str(variant))
		var model := variant / TownsfolkArt.COLOURWAYS
		models[model] = models.get(model, 0) + 1
		colours[variant % TownsfolkArt.COLOURWAYS] = true
	assert_eq(models.size(), TownsfolkArt.MODELS, "all twelve walk about")
	assert_eq(colours.size(), TownsfolkArt.COLOURWAYS)
	assert_true(models[3] < models[0], "the monk is met less often than the craftsman")
