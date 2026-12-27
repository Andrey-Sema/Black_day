extends TestCase
## The commanders' window (0.41.0): heroes and captains as cards, equipment put on with one
## click, a squad given and taken back; every order goes out as a campaign request.

var _db: GameDB
var _state: CampaignState
var _window: CommandersWindow
var _asked: Array[String] = []


func before_each() -> void:
	UiTheme.install()
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_state = CampaignState.start(_db, 11, AssaultDirector.Difficulty.RECRUIT, 0)
	_state.earn("assault", 5000)
	_window = CommandersWindow.new()
	_asked.clear()
	_window.requested.connect(
		func(action: String, argument: String) -> void: _asked.append(action + " " + argument)
	)
	tree.root.add_child(_window)


func after_each() -> void:
	_window.free()


func test_every_hero_and_captain_has_a_card_and_the_first_captain_is_open() -> void:
	_captain(1, 0)
	_window.observe(_state, _db)
	_window.open()
	assert_true(_window.visible)
	assert_true(_window.cards.has("%d 1" % CommandersWindow.Kind.CAPTAIN))
	assert_true(_window.cards.has("%d 0" % CommandersWindow.Kind.SCHOOL))
	assert_true(_window.cards["%d 1" % CommandersWindow.Kind.CAPTAIN].button_pressed)
	var heroes := _state.roster.filter(
		func(row: Dictionary) -> bool:
			return _db.get_unit(StringName(str(row["kind"]))).has_tag(&"hero")
	)
	for row: Dictionary in heroes:
		var id := DataConvert.to_int(row["id"])
		assert_true(_window.cards.has("%d %d" % [CommandersWindow.Kind.HERO, id]))


func test_a_captain_takes_a_squad_and_a_weapon_with_one_click_each() -> void:
	_captain(1, 0)
	var item := PlayerCaptainEquipment.Item.new()
	item.serial = 1
	item.kind = &"weapon_muster_sword"
	_state.captains.equipment.items[1] = item
	_window.observe(_state, _db)
	_window.open()
	_window.orders["assign 1"].pressed.emit()
	_window.orders["slot weapon"].pressed.emit()
	_window.orders["captain_equipment_equip 1 weapon 1"].pressed.emit()
	assert_eq(_asked, ["captain_assign 1 1", "captain_equipment_equip 1 weapon 1"] as Array[String])


func test_the_hero_page_sells_gear_through_the_campaign() -> void:
	_window.observe(_state, _db)
	_window.open()
	var hero := 0
	for row in _state.roster:
		if _db.get_unit(StringName(str(row["kind"]))).has_tag(&"hero"):
			hero = DataConvert.to_int(row["id"])
	assert_true(hero > 0)
	_window.cards["%d %d" % [CommandersWindow.Kind.HERO, hero]].pressed.emit()
	_window.orders["gear %d 2" % hero].pressed.emit()
	assert_eq(_asked, ["gear %d 2" % hero] as Array[String])


func test_every_piece_of_equipment_has_a_picture_and_all_its_bonuses_in_words() -> void:
	for entry: PlayerCaptainEquipmentCatalog.Entry in _db.captain_equipment.entries:
		assert_true(EquipmentArt.form_of(entry) in EquipmentArt.FORMS, str(entry.id))
		assert_true(EquipmentArt.icon(entry) != null)
		assert_eq(EquipmentArt.lines(entry.bonuses).size(), entry.bonuses.size(), str(entry.id))
	var sheet := EquipmentArt.SHEET.get_size()
	assert_eq(sheet, EquipmentArt.CELL * Vector2(3.0, EquipmentArt.FORMS.size()))


func _captain(id: int, squad: int) -> void:
	var officer := PlayerCaptain.new()
	officer.id = id
	officer.kind = _db.player_captains.entries[0].id
	officer.origin_rank = 1
	officer.squad_id = squad
	_state.captains.owned[id] = officer
