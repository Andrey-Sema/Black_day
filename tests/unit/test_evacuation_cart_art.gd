extends TestCase


func test_cargo_uses_distinct_art_without_replacing_the_ordinary_cart() -> void:
	var gold := OpeningArt.cargo_texture("gold")
	var powder := OpeningArt.cargo_texture("powder")
	var ordinary := OpeningArt.cargo_texture("")
	assert_eq(gold.resource_path, "res://assets/art/fortress/citadel/supply_cart_gold.png")
	assert_eq(powder.resource_path, "res://assets/art/fortress/citadel/supply_cart_powder.png")
	assert_eq(ordinary, CitadelCourt.SUPPLY_CART)
	assert_true(gold != powder and gold != ordinary and powder != ordinary)
	assert_eq(gold.get_size(), ordinary.get_size())
	assert_eq(powder.get_size(), ordinary.get_size())
