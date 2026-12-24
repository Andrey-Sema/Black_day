extends TestCase
## The morning squad picker of a big garrison (UiTiles.fill_roster): from ROSTER_GROUP_FROM
## squads the rows go by kind under a heading per kind, and the chosen squad stays chosen.

var _picker: OptionButton


func after_each() -> void:
	if is_instance_valid(_picker):
		_picker.free()


func _state(squads: int) -> CampaignState:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 7, 0, 0)
	state.roster.clear()
	var kinds: Array[StringName] = [&"archer", &"militia", &"pikeman"]
	for index in squads:
		state.reinforce(db.get_unit(kinds[index % kinds.size()]))
	return state


func test_a_small_roster_keeps_its_order_without_headings() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _state(UiTiles.ROSTER_GROUP_FROM - 1)
	_picker = OptionButton.new()
	UiTiles.fill_roster(_picker, db, state.roster)
	assert_eq(_picker.item_count, state.roster.size())
	for index in _picker.item_count:
		assert_false(_picker.is_item_separator(index))
	assert_eq(UiTiles.picker_value(_picker), str(state.roster[0]["id"]))


func test_forty_squads_go_by_kind_and_the_chosen_squad_stays_chosen() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _state(40)
	_picker = OptionButton.new()
	UiTiles.fill_roster(_picker, db, state.roster)
	assert_eq(_picker.item_count, 43, "40 squads and three headings")
	assert_true(_picker.is_item_separator(0))
	assert_false(_picker.is_item_separator(_picker.selected), "a squad is chosen, not a heading")
	var archer_fit := 0
	for row: Dictionary in state.roster:
		if str(row["kind"]) == "archer":
			archer_fit += DataConvert.to_int(row["fit"])
	assert_eq(_picker.get_item_text(0), "%s ×14 · %d fit" % [UiText.unit(&"archer"), archer_fit])
	var kinds: PackedStringArray = []
	for index in _picker.item_count:
		if _picker.is_item_separator(index):
			continue
		var id := UiTiles.picker_value_at(_picker, index)
		for row: Dictionary in state.roster:
			if str(row["id"]) == id:
				if kinds.is_empty() or kinds[-1] != str(row["kind"]):
					kinds.append(str(row["kind"]))
	assert_eq(kinds, PackedStringArray(["archer", "militia", "pikeman"]), "each kind in one run")
	var last := str(state.roster[-1]["id"])
	UiTiles.picker_select(_picker, last)
	UiTiles.fill_roster(_picker, db, state.roster)
	assert_eq(UiTiles.picker_value(_picker), last)


func test_a_changed_squad_refills_the_list() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _state(3)
	_picker = OptionButton.new()
	UiTiles.fill_roster(_picker, db, state.roster)
	_picker.select(1)
	var text := _picker.get_item_text(0)
	UiTiles.fill_roster(_picker, db, state.roster)
	assert_eq(_picker.get_item_text(0), text)
	assert_eq(_picker.selected, 1, "the same roster leaves the list alone")
	state.roster[0]["fit"] = 1
	UiTiles.fill_roster(_picker, db, state.roster)
	assert_true(_picker.get_item_text(0) != text, "a loss shows")
	assert_eq(_picker.selected, 1, "and the chosen squad stays chosen")
