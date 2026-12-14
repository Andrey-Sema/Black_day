extends TestCase
## The shop and ad catalog (data/monetization.json): what is accepted and what switches the
## whole catalog off.


func _catalog(products: Array, placements: Array = []) -> MonetizationCatalog:
	var text := JSON.stringify({"version": 1, "products": products, "placements": placements})
	return MonetizationCatalog.parse(text, "test")


func _gems(id: String, amount: int = 100) -> Dictionary:
	return {
		"id": id,
		"type": "consumable",
		"grant": {"kind": "currency", "id": "gems", "amount": amount},
	}


func test_shipped_catalog_is_empty_and_valid() -> void:
	var catalog := MonetizationCatalog.load_file()
	assert_empty(catalog.errors, "data/monetization.json")
	assert_true(catalog.is_empty(), "nothing is sold or shown until offers are designed")


func test_reads_products_and_placements() -> void:
	var catalog := _catalog(
		[
			_gems("gems.small"),
			{
				"id": "banner_pack",
				"type": "non_consumable",
				"grant": {"kind": "item", "id": "banners"},
			},
		],
		[
			{
				"id": "daily_coins",
				"grant": {"kind": "currency", "id": "coins", "amount": 50},
				"cooldown_seconds": 300,
				"daily_limit": 5,
				"android_unit": "ca-app-pub-1234567890123456/1234567890",
			},
		]
	)
	assert_empty(catalog.errors)
	assert_eq(catalog.product_ids(), PackedStringArray(["gems.small", "banner_pack"]))
	assert_true(catalog.is_consumable("gems.small"))
	assert_false(catalog.is_consumable("banner_pack"))
	assert_eq(catalog.placement("daily_coins").get("daily_limit"), 5)
	var coins := {"kind": "currency", "id": "coins", "amount": 50}
	assert_eq(catalog.placement("daily_coins").get("grant"), coins)


func test_any_error_switches_the_whole_catalog_off() -> void:
	var bad_products: Array = [
		{"id": "sub", "type": "subscription", "grant": {"kind": "item", "id": "vip"}},
		{"id": "pack", "type": "consumable", "grant": {"kind": "item", "id": "sword"}},
		_gems("Big Pack"),
		_gems("half", 0),
		{"id": "skin", "type": "non_consumable", "grant": _gems("x")["grant"]},
	]
	for entry: Variant in bad_products:
		var catalog := _catalog([_gems("fine"), entry])
		assert_eq(catalog.errors.size(), 1, "one error for %s" % JSON.stringify(entry))
		assert_true(catalog.is_empty(), "no half-loaded shop for %s" % JSON.stringify(entry))
	var duplicate := _catalog([_gems("same"), _gems("same")])
	assert_eq(duplicate.errors.size(), 1, "duplicate ids")


func test_rejects_bad_placements() -> void:
	var grant := {"kind": "currency", "id": "coins", "amount": 10}
	var bad: Array = [
		{"id": "a", "grant": grant, "daily_limit": 0},
		{"id": "b", "grant": grant, "daily_limit": MonetizationCatalog.MAX_DAILY_LIMIT + 1},
		{"id": "c", "grant": grant, "cooldown_seconds": -5},
		{"id": "d", "grant": grant, "android_unit": "https://example.com/ad"},
		{"id": "e", "grant": {"kind": "item", "id": "sword"}},
	]
	for entry: Variant in bad:
		var catalog := _catalog([], [entry])
		assert_eq(catalog.errors.size(), 1, "one error for %s" % JSON.stringify(entry))


func test_refuses_unknown_version_and_broken_json() -> void:
	assert_false(MonetizationCatalog.parse('{"version": 2}').errors.is_empty())
	assert_false(MonetizationCatalog.parse("not json").errors.is_empty())


func test_ad_unit_and_id_rules() -> void:
	assert_true(MonetizationCatalog.is_ad_unit(AdBackend.TEST_UNIT_ANDROID))
	assert_false(MonetizationCatalog.is_ad_unit("ca-app-pub-3940256099942544~3347511713"))
	assert_true(MonetizationCatalog.is_valid_id("gems_100.pack"))
	assert_false(MonetizationCatalog.is_valid_id("_gems"))
	assert_false(MonetizationCatalog.is_valid_id("Gems"))
