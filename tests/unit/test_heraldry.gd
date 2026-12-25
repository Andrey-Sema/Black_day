extends TestCase
## Two liveries: the player wears one, the enemy the other, and the colour-blind pair is apart.


func test_the_enemy_always_wears_the_other_livery() -> void:
	assert_eq(Heraldry.NAMES.size(), 2)
	for own in Heraldry.NAMES.size():
		assert_eq(Heraldry.other(Heraldry.other(own)), own)
		assert_true(Heraldry.other(own) != own)


func test_the_sculpted_soldiers_wear_two_cloths_and_the_painted_ones_the_banner() -> void:
	var art := SoldierArt.new()
	art.palettes(1, 0)
	var sculpted := art._batch(&"swordsman").node.material as ShaderMaterial
	var painted := art._batch(&"militia").node.material as ShaderMaterial
	assert_eq(sculpted.get_shader_parameter("cloth_blue"), Heraldry.CLOTH[1])
	assert_eq(sculpted.get_shader_parameter("second_blue"), Heraldry.SECOND[1])
	assert_eq(sculpted.get_shader_parameter("cloth_red"), Heraldry.CLOTH[0])
	assert_eq(painted.get_shader_parameter("cloth_blue"), Heraldry.BANNER[1])
	assert_eq(SiegeCrewArt.cloth, Heraldry.BANNER[0])
	art.palettes(1, 0, true)
	assert_eq(sculpted.get_shader_parameter("cloth_blue"), Heraldry.SAFE_CLOTH[0])
	assert_eq(painted.get_shader_parameter("cloth_red"), Heraldry.SAFE_CLOTH[1])
	assert_eq(SiegeCrewArt.cloth, Heraldry.SAFE_CLOTH[1])
	art.palettes(0, 1)
	art.free()


func test_every_two_cloth_type_has_all_three_dyes_in_its_mask() -> void:
	for kind in ArmySpriteCatalog.TWO_CLOTHS:
		var mask := ArmySpriteCatalog.texture(kind, true).get_image()
		mask.convert(Image.FORMAT_RGBA8)
		var seen := Vector3i.ZERO
		for y in range(0, int(ArmySpriteCatalog.CELL.y)):
			for x in range(0, int(ArmySpriteCatalog.CELL.x)):
				var dye := mask.get_pixel(x, y)
				seen += Vector3i(int(dye.r > 0.5), int(dye.g > 0.5), int(dye.b > 0.5))
		assert_true(mini(seen.x, mini(seen.y, seen.z)) > 20, "%s: %s" % [kind, seen])
