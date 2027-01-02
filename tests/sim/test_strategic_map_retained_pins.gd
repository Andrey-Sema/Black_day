extends TestCase
## The retained chart only skips layout and styles when the actual public
## presentation is unchanged. The signed order/result path remains independent.

const LOOK = preload("res://src/ui/strategic_map_look.gd")
const RUN := "map_retained_pins"
var _board: StrategicMapBoard
var _locale := ""


func before_each() -> void:
	_locale = TranslationServer.get_locale()


func after_each() -> void:
	if is_instance_valid(_board):
		_board.queue_free()
	TranslationServer.set_locale(_locale)
	await frames(2)


func _fixture(expanded: bool, empty: bool = false, battle: bool = false) -> StrategicChapter:
	var path := StrategicChapter.EXPANDED_PATH if expanded else StrategicChapter.PATH
	var raw: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	raw["orders"] = []
	raw["stocks"]["player_gold"]["gold"] = 0 if empty else 1000
	for road: Dictionary in raw["roads"]:
		road["minutes"] = 60
	if empty:
		raw["armies"][0]["party"] = []
		for site: Dictionary in raw["holdings"]["sites"]:
			site["yields"] = []
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	db.get_unit(&"militia").cost_gold = 17
	if battle:
		raw.erase("retinue")
		for mission: String in raw["permits"]:
			raw["permits"][mission]["amounts"] = {"gold": 100, "powder": 10}
		for row: Dictionary in raw["entries"]:
			row["calendar"] = [
				{
					"day": 1,
					"clock": 60,
					"vanguard": 0,
					"crowd": 100,
					"marches": [{"at": 55, "from": "east", "kind": "militia", "men": 4}]
				}
			]
	return StrategicChapter.parse(JSON.stringify(raw), db)


func _open(chapter: StrategicChapter, slot: String) -> StrategicCampaign:
	assert_empty(chapter.errors)
	var campaign := StrategicCampaign.begin(chapter, RUN, slot)
	assert_true(campaign != null)
	if campaign == null:
		return null
	_board = StrategicMapBoard.new()
	tree.root.add_child(_board)
	_board.set_size(Vector2(1045, 600))
	_board.bind(campaign)
	await frames(4)
	return campaign


static func _signed(campaign: StrategicCampaign) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(
		StoryCampaignCheckpoint.slot_path(campaign.snapshot.run_id, campaign.snapshot.slot_id)
	)


func test_unchanged_styles_survive_clock_commits_but_marker_and_locale_refresh() -> void:
	TranslationServer.set_locale("en")
	var campaign := await _open(_fixture(true), "march")
	if campaign == null:
		return
	_board.set_size(Vector2(880, 600))
	await frames(3)
	assert_true(_board._numbered)
	var pin := _board.place_button("north_track")
	var style := pin.get_theme_stylebox("normal")
	var english := pin.tooltip_text
	var bounds := Rect2(pin.position, pin.size)
	var before := _signed(campaign)
	_board.bind(campaign)
	await frames(3)
	assert_true(style == pin.get_theme_stylebox("normal"), "no new unchanged style")
	assert_eq(Rect2(pin.position, pin.size), bounds)
	assert_eq(_signed(campaign), before)
	assert_true(campaign.march("north_track"), campaign.problem)
	_board.bind(campaign)
	var marker := _board.marker(campaign.chapter.army)
	assert_eq(campaign.advance(8), 8)
	_board.bind(campaign)
	assert_true(_board.marker(campaign.chapter.army).distance_to(marker) > 0.1)
	assert_true(style == pin.get_theme_stylebox("normal"), "clock not presentation style")
	var advanced := _signed(campaign)
	assert_true(advanced != before)
	TranslationServer.set_locale("ru")
	_board.bind(campaign)
	await frames(3)
	assert_true(pin.tooltip_text != english)
	assert_true(pin.tooltip_text.begins_with(tr(campaign.chapter.place("north_track"))))
	_board.set_size(Vector2(740, 380))
	await frames(3)
	assert_true(_board._map_rect.encloses(Rect2(pin.position, pin.size)))
	assert_eq(_signed(campaign), advanced)


func test_actual_native_battle_removes_contested_pin_style_and_keeps_other_styles() -> void:
	var campaign := await _open(_fixture(false, false, true), "held")
	if campaign == null:
		return
	_board.set_size(Vector2(440, 380))
	await frames(3)
	assert_true(_board._numbered)
	var contested := _board.place_button("river_post")
	var other := _board.place_button("river_mill")
	var before_style := contested.get_theme_stylebox("normal")
	var other_style := other.get_theme_stylebox("normal")
	assert_true(contested.tooltip_text.contains(tr("Battle ahead")))
	assert_true(campaign.march("river_post"), campaign.problem)
	assert_eq(campaign.advance(60), 60)
	assert_true(campaign.fight(1), campaign.problem)
	if campaign.battle == null:
		return
	for i in 40:
		if campaign.battle.world().get_winner() != SimWorld.NO_WINNER:
			break
		campaign.battle.step(100)
	assert_true(campaign.conclude(), campaign.problem)
	assert_true(campaign.snapshot.story.fact("river_watch_held"))
	var bytes := _signed(campaign)
	_board.bind(campaign)
	await frames(3)
	assert_false(contested.tooltip_text.contains(tr("Battle ahead")))
	assert_false(before_style == contested.get_theme_stylebox("normal"))
	assert_true(other_style == other.get_theme_stylebox("normal"))
	assert_eq(
		_board._pin_icons["river_post"], LOOK.icon(str(LOOK.PLACE_ICONS.get("river_post", "")))
	)
	assert_eq(_signed(campaign), bytes)


func test_decorative_alternatives_keep_two_exact_paths_even_when_the_real_march_is_refused(
) -> void:
	var campaign := StrategicCampaign.begin(_fixture(true, true), RUN, "empty")
	assert_true(campaign != null)
	if campaign == null:
		return
	var before := _signed(campaign)
	var paths := StrategicMapPreview.approaches(campaign)
	assert_eq(paths.size(), 2)
	for side: String in ["north", "south"]:
		var plan: Dictionary = paths[side]
		var path: PackedStringArray = plan["full_route"]
		var old := StrategicMapPreview.route(campaign, path[1])
		assert_eq(old["route"], path.slice(0, 2))
		assert_eq(plan["waypoint"], path[1])
		assert_eq(plan["full_minutes"], 60 * (path.size() - 1))
		assert_eq(StrategicMapPreview.describe(campaign, path)["known_stops"], plan["known_stops"])
	assert_false(DataConvert.to_bool(campaign.march_quote("north_track")["ok"]))
	assert_eq(_signed(campaign), before)
