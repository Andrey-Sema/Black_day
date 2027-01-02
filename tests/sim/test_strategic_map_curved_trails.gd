extends TestCase
## Real chart board, fixed fixture travel minutes, no changes to the signed
## route. The moving icon follows the same curved road as the map strokes.

const GEO = preload("res://src/view/strategic_route_geometry.gd")
const TRAIL = preload("res://src/view/strategic_map_trails.gd")
const LOOK = preload("res://src/ui/strategic_map_look.gd")
var _screen: StrategicMapScreen


func after_each() -> void:
	if is_instance_valid(_screen):
		_screen.queue_free()
	await frames(2)
	_screen = null


func _fixture(expanded: bool, moved_anchor: bool = false) -> StrategicChapter:
	var path := StrategicChapter.EXPANDED_PATH if expanded else StrategicChapter.PATH
	var raw: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	for road: Dictionary in raw["roads"] as Array:
		road["minutes"] = 20
	raw["orders"] = []
	if moved_anchor:
		for node: Dictionary in raw["nodes"] as Array:
			if node["id"] == "west_fork":
				node["at"][0] = 929
	return StrategicChapter.parse(JSON.stringify(raw), GameDB.load_default(SimWorld.TICK_RATE))


func _open(chapter: StrategicChapter, slot: String) -> StrategicCampaign:
	assert_empty(chapter.errors)
	var campaign := StrategicCampaign.begin(chapter, "map_curve_board_tests", slot)
	assert_true(campaign != null)
	_screen = StrategicMapScreen.new()
	tree.root.add_child(_screen)
	_screen.set_process(false)
	_screen.size = Vector2(1280, 720)
	_screen.open(campaign)
	await frames(4)
	return campaign


func _signed(campaign: StrategicCampaign) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(
		StoryCampaignCheckpoint.slot_path(campaign.snapshot.run_id, campaign.snapshot.slot_id)
	)


func test_classic_marker_uses_registered_curve_at_the_same_committed_minute() -> void:
	await _check_curve(false)


func test_expanded_marker_uses_registered_curve_at_the_same_committed_minute() -> void:
	await _check_curve(true)


func _check_curve(expanded: bool) -> void:
	var chapter := _fixture(expanded)
	var campaign := await _open(chapter, "expanded" if expanded else "classic")
	var a := "west_fork"
	var b := "north_track" if expanded else "river_post"
	var board := _screen.board
	var trails := board.get("_geometry") as RefCounted
	assert_true(trails != null and DataConvert.to_bool(trails.get("_registered")))
	_screen.select_place(b)
	assert_eq(_screen._preview["route"], PackedStringArray([a, b]))
	_screen.confirm_march()
	assert_true(campaign.snapshot.turn.is_marching(chapter.army))
	var original := _signed(campaign)
	var path := GEO.path(chapter.id, expanded, a, b, chapter.point(a), chapter.point(b))
	assert_true(path.size() > 2)
	for extent: Vector2 in [Vector2(1280, 720), Vector2(740, 380), Vector2(390, 844)]:
		_screen.size = extent
		await frames(4)
		var projected := GEO.project(path, board._map_rect)
		if trails != null:
			assert_eq(
				trails.call(&"edge", a, b), projected, "paint and marker use the same polyline"
			)
		assert_eq(projected[0], board.chart_point(chapter.point(a)))
		assert_eq(projected[-1], board.chart_point(chapter.point(b)))
		board.animate(10.0)
		var mark := board.marker(chapter.army)
		assert_near(mark.distance_to(GEO.sample(projected, 0.5)), 0.0, 0.001)
		assert_true(mark.distance_to(projected[0].lerp(projected[-1], 0.5)) > 0.1)
		assert_eq(_signed(campaign), original, "resizing/drawing did not save")
	board.animate(8.0)
	var expected := board.marker(chapter.army)
	assert_eq(campaign.snapshot.turn.minute(), 0)
	assert_eq(campaign.advance(8), 8)
	_screen.refresh_from_campaign()
	assert_near(board.marker(chapter.army).distance_to(expected), 0.0, 0.001)
	assert_eq(campaign.snapshot.turn.minute(), 8)
	var saved := _signed(campaign)
	assert_true(saved != original)
	board.animate(12.0)
	assert_eq(board.marker(chapter.army), board.chart_point(chapter.point(b)))
	assert_eq(campaign.snapshot.turn.minute(), 8, "the displayed arrival is not a receipt")
	assert_eq(_signed(campaign), saved)


func test_stale_anchor_and_missing_chart_fall_back_to_a_straight_stroke() -> void:
	var chapter := _fixture(false, true)
	var campaign := await _open(chapter, "fallback")
	var board := _screen.board
	var a := "west_fork"
	var b := "river_post"
	var from := board.chart_point(chapter.point(a))
	var to := board.chart_point(chapter.point(b))
	var trails := board.get("_geometry") as RefCounted
	if trails != null:
		assert_eq(trails.call(&"edge", a, b), PackedVector2Array([from, to]))
	var unpainted := TRAIL.new()
	unpainted.bind(_fixture(true), LOOK.texture(LOOK.CHART))
	unpainted.resize(board._map_rect)
	var real_chapter: StrategicChapter = unpainted._chapter
	assert_false(unpainted._registered, "expanded data cannot use classic chart art registration")
	assert_eq(
		unpainted.edge(a, "north_track"),
		PackedVector2Array(
			[
				board.chart_point(real_chapter.point(a)),
				board.chart_point(real_chapter.point("north_track"))
			]
		)
	)
	var original := _signed(campaign)
	_screen.select_place(b)
	assert_eq(_screen._preview["route"], PackedStringArray([a, b]))
	assert_eq(_signed(campaign), original)


func test_all_intermediate_waypoints_have_imported_icons_without_replacing_battle_marks() -> void:
	var chapter := _fixture(true)
	var campaign := await _open(chapter, "waypoint_art")
	for node: String in ["north_track", "north_ridge", "south_track", "south_bank", "west_road"]:
		var art := LOOK.icon(str(LOOK.PLACE_ICONS.get(node, "")))
		assert_true(art != null, "original authored place icon for %s" % node)
		if art == null:
			continue
		assert_eq(art.get_size(), Vector2(96, 96))
		var battle_mark := LOOK.mission_icon(campaign.mission_at(node))
		var expected := battle_mark if battle_mark != null else art
		assert_true(_screen.board._pin_icons[node] == expected)
		assert_true(_screen._itinerary._location_buttons[node].icon == expected)
