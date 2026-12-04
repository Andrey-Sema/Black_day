extends TestCase
## The keep's quarry, market and barracks open a popup when clicked (0.20.0, a playtest):
## the quarry takes up to six townsfolk who mend the walls in battle.

const TRANSLATIONS := preload("res://tests/sim/test_translations.gd")

var _db: GameDB
var _state: CampaignState
var _world: SimWorld
var _popup: BuildingPopup
var _asked: Array[PackedStringArray] = []


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_state = CampaignState.start(_db, 77, 1, 0)
	_state.earn("assault", 6000)
	for kind: String in ["house", "quarry", "market", "barracks"]:
		assert_eq(_state.build(_db, kind), "", kind)
	_world = BattleSetup.from_replay(_db, CampaignBattle.scenario(_state, _db))
	_popup = BuildingPopup.new()
	_asked.clear()
	_popup.requested.connect(
		func(action: String, argument: String) -> void:
			_asked.append(PackedStringArray([action, argument]))
	)


func test_a_click_on_each_building_opens_its_popup() -> void:
	for kind: String in BuildingPopup.KINDS:
		var building := _building(kind)
		assert_true(building != null, "%s stands in the keep" % kind)
		var canvas := BattleSpace.PROJECTION * building.point
		assert_eq(BuildingPopup.building_at(_world, canvas), building, kind)
		assert_true(_popup.try_open(_world, canvas, Vector2(400, 300), Vector2(1600, 900)))
		assert_eq(_popup.kind, kind)
	var far := BattleSpace.PROJECTION * Vector2(_world.bounds.end.x - 40.0, 300.0)
	assert_true(BuildingPopup.building_at(_world, far) == null, "the open field is no building")
	_popup.free()


func test_the_quarry_takes_up_to_six_workers_from_the_townsfolk() -> void:
	var flow := CampaignFlow.new()
	flow.db = _db
	flow.state = _state
	_popup.requested.connect(flow.receive)
	_popup.open("quarry", Vector2.ZERO, Vector2(1600, 900))
	var more := _button("crew_more")
	for i in 8:
		_popup.refresh(_state, _world)
		if not more.disabled:
			more.pressed.emit()
			flow.process(_world, null)
	assert_eq(_state.quarry_crew, mini(6, _db.rules.settlement.house_first_reserve))
	assert_eq(Settlement.quarry_workers(_state), _state.quarry_crew, "every worker mends")
	_popup.refresh(_state, _world)
	assert_true(more.disabled, "full or no townsfolk left")
	_button("crew_less").pressed.emit()
	assert_eq(_asked.back(), PackedStringArray(["crew", "-1"]))
	_popup.free()


func test_market_and_barracks_offer_their_actions() -> void:
	_popup.open("market", Vector2.ZERO, Vector2(1600, 900))
	_popup.refresh(_state, _world)
	assert_true(_button("powder").visible and not _button("powder").disabled)
	assert_true(_button("crystals").visible)
	_button("crystals").pressed.emit()
	assert_eq(_asked.back(), PackedStringArray(["stock", "mana"]))
	assert_false(_button("crew_more").visible, "no quarry buttons at the market")
	var pages: Array[StringName] = []
	_popup.page_requested.connect(func(id: StringName) -> void: pages.append(id))
	_popup.open("barracks", Vector2.ZERO, Vector2(1600, 900))
	_popup.refresh(_state, _world)
	_button("army").pressed.emit()
	assert_eq(pages, [&"army"] as Array[StringName])
	_state.phase = CampaignState.Phase.ASSAULT
	_popup.refresh(_state, _world)
	assert_true(_button("army").disabled, "orders wait for the morning")
	_popup.refresh(null, _world)
	assert_false(_popup.visible, "no campaign, no popup")
	_popup.free()


func test_every_text_is_russian() -> void:
	var locale := TranslationServer.get_locale()
	TranslationServer.set_locale("ru")
	tree.root.add_child(_popup)
	var checker := TRANSLATIONS.new()
	var found: Dictionary[String, bool] = {}
	for kind: String in BuildingPopup.KINDS:
		_popup.open(kind, Vector2.ZERO, Vector2(1600, 900))
		_popup.refresh(_state, _world)
		checker._collect(_popup, found)
	TranslationServer.set_locale(locale)
	_popup.queue_free()
	assert_true(found.is_empty(), "untranslated: %s" % [found.keys()])


func _building(kind: String) -> SiegeBuilding:
	for building in _world.siege.works.buildings:
		if building.kind == kind:
			return building
	return null


func _button(key: String) -> Button:
	return _popup._buttons[key]
