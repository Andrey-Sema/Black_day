extends TestCase
## Real strategic orders, explicit recovery/muster actions and signed state.
## Each fixture owns the price, dawn grant, march time and wounded return day.

const RUN := "map_readiness_ui"
const PRICE := 17
const DAILY_GRANT := 22
const MARCH := 60
var _screen: StrategicMapScreen
var _campaign: StrategicCampaign


func after_each() -> void:
	if is_instance_valid(_screen):
		_screen.queue_free()
	await frames(3)
	_screen = null


func _fixture(expanded: bool, gold: int, income: bool, hostile: bool = false) -> StrategicChapter:
	var path := StrategicChapter.EXPANDED_PATH if expanded else StrategicChapter.PATH
	var raw: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	raw["stocks"]["player_gold"] = {"gold": gold}
	raw["armies"][0]["party"] = []
	raw["orders"] = []
	for road: Dictionary in raw["roads"] as Array:
		road["minutes"] = MARCH
	for site: Dictionary in raw["holdings"]["sites"]:
		if hostile and site["node"] == "river_post":
			site["controller"] = "union"
		if income:
			for grant: Dictionary in site["yields"]:
				grant["amounts"] = {"gold": DAILY_GRANT / 2}
		else:
			site["yields"] = []
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var militia := db.get_unit(&"militia")
	militia.cost_gold = PRICE
	militia.squad_size = 4
	return StrategicChapter.parse(JSON.stringify(raw), db)


func _open(
	chapter: StrategicChapter, slot: String, survivors: CampaignState = null, story: bool = false
) -> void:
	assert_empty(chapter.errors)
	_campaign = StrategicCampaign.begin(chapter, RUN, slot, survivors)
	assert_true(_campaign != null)
	_screen = StrategicMapScreen.new()
	_screen.battle_requested.connect(func(_value: StrategicCampaign) -> void: pass)
	tree.root.add_child(_screen)
	_screen.set_process(false)
	_screen.size = Vector2(1280, 720)
	if story:
		StrategicMapStory.mount(_screen)
	_screen.open(_campaign)
	await frames(5)


func _signed() -> PackedByteArray:
	return FileAccess.get_file_as_bytes(
		StoryCampaignCheckpoint.slot_path(_campaign.snapshot.run_id, _campaign.snapshot.slot_id)
	)


func _action() -> Button:
	var ready := _screen.get("_readiness") as RefCounted
	var button := ready.get("button") as Button if ready != null else null
	assert_true(button != null, "contextual readiness action exists")
	return button


func _dismiss_story() -> void:
	var talk := _screen.dialogue_host().get_node_or_null("StrategicTalk") as StrategicTalk
	if talk == null:
		return
	for i in 18:
		if not talk.visible:
			break
		(talk._options.get_child(0) as Button).pressed.emit()
		await frames(2)
	assert_false(talk.visible)


func _wait_done() -> void:
	for i in 10:
		await frames(1)
		if not _screen._skip.active:
			return
	fail("bounded wait did not reach a stop within ten frames")


func test_empty_column_shows_price_and_shortage_before_any_attempt_and_waits_one_dawn() -> void:
	await _open(_fixture(true, 0, true), "empty")
	var before := _signed()
	_screen.select_place("north_track")
	await frames(3)
	assert_true(_screen._confirm.disabled, "cannot offer a march that readiness refuses")
	assert_true(_screen._route.text.contains(tr("No fit squads.")))
	assert_true(_screen._route.text.contains(str(PRICE)))
	assert_true(_screen._route.text.contains(tr(_campaign.chapter.place("west_fork"))))
	assert_eq(_signed(), before)
	assert_eq(_campaign.problem, "", "preview is not an attempted order")
	_screen._confirm.pressed.emit()
	assert_false(_campaign.snapshot.turn.is_marching(_campaign.chapter.army))
	assert_eq(_signed(), before)
	var action := _action()
	if action == null:
		return
	assert_true(action.visible and not action.disabled)
	assert_eq(action.text, tr("Wait until day %d") % 2)
	action.pressed.emit()
	await _wait_done()
	assert_eq(_campaign.snapshot.turn.minute(), StrategicTurn.DAY_MINUTES)
	assert_eq(_campaign.gold(), DAILY_GRANT)
	assert_true(_screen._confirm.disabled, "non-recruiting battle stop still needs living troops")
	assert_true(action.visible and not action.disabled)
	action.pressed.emit()
	await frames(3)
	assert_true(_screen._retinue.base.visible)
	var price := _campaign.gold()
	var saved := _signed()
	assert_eq(price, DAILY_GRANT)
	_screen._retinue.base._recruit_button.pressed.emit()
	await frames(3)
	assert_eq(_campaign.gold(), DAILY_GRANT - PRICE)
	assert_true(_signed() != saved)
	assert_eq(_campaign.snapshot.estate.treasury.base_spends().size(), 1)
	assert_false(_screen._confirm.disabled)
	assert_false(_campaign.snapshot.turn.is_marching(_campaign.chapter.army))
	_screen._confirm.pressed.emit()
	assert_true(_campaign.snapshot.turn.is_marching(_campaign.chapter.army))


func test_affordable_recruitment_at_battle_post_is_explained_and_fight_waits_for_paid_muster(
) -> void:
	await _open(_fixture(false, PRICE, false), "pending")
	_screen.select_place("river_post")
	await frames(2)
	assert_false(_screen._confirm.disabled, "authority allows a real future paid muster")
	assert_true(_screen._route.text.contains(tr("No fit squads.")))
	assert_true(_screen._route.text.contains(str(PRICE)))
	_screen.confirm_march()
	assert_eq(_campaign.advance(MARCH), MARCH)
	_screen.refresh_from_campaign()
	await frames(3)
	assert_true(_campaign.snapshot.pending_request() != null)
	var before := _signed()
	assert_true(_screen._fight.disabled, "do not offer an empty deployment")
	_screen._fight.pressed.emit()
	await frames(2)
	assert_false(_screen._retinue.preparation.visible)
	assert_eq(_signed(), before)
	var action := _action()
	if action == null:
		return
	assert_true(action.visible and not action.disabled)
	action.pressed.emit()
	await frames(2)
	assert_true(_screen._retinue.base.visible)
	assert_eq(_signed(), before, "opening muster is read-only")
	_screen._retinue.base._recruit_button.pressed.emit()
	await frames(3)
	assert_eq(_campaign.gold(), 0)
	assert_false(_screen._fight.disabled)
	assert_true(_campaign.snapshot.pending_request() != null)
	_screen._fight.pressed.emit()
	await frames(3)
	assert_true(_screen._retinue.preparation.visible)
	assert_false(_screen._retinue.preparation._confirm.disabled)
	assert_eq(_screen._retinue.preparation._selected(StrategicRetinuePanel.DEPLOY).size(), 1)


func test_wait_for_recovery_stops_at_mandatory_dawn_then_exact_recovery_day() -> void:
	var chapter := _fixture(false, 0, false)
	var survivors := chapter.prepare("river_watch")
	survivors.roster.clear()
	survivors.reinforce(chapter.db.get_unit(&"militia"))
	survivors.roster[0]["fit"] = 0
	survivors.roster[0]["wounded"] = [survivors.day + 2]
	await _open(chapter, "wounded", survivors, true)
	await _dismiss_story()
	_screen.select_place("river_post")
	await frames(2)
	assert_true(_screen._confirm.disabled)
	assert_true(_screen._route.text.contains(tr("Recovery on day %d.") % 3))
	var action := _action()
	if action == null:
		return
	assert_eq(action.text, tr("Wait until day %d") % 3)
	var before := _signed()
	action.pressed.emit()
	await _wait_done()
	assert_eq(_campaign.snapshot.turn.minute(), StrategicTurn.DAY_MINUTES)
	assert_true(_screen._dialogue_blocked, "authored dawn dialogue interrupted the wait")
	assert_true(_signed() != before)
	assert_false(_campaign.snapshot.estate.can_deploy(_campaign.chapter.army, 2))
	await _dismiss_story()
	assert_eq(action.text, tr("Wait until day %d") % 3)
	action.pressed.emit()
	await _wait_done()
	assert_eq(_campaign.snapshot.turn.minute(), 2 * StrategicTurn.DAY_MINUTES)
	assert_true(_campaign.snapshot.estate.can_deploy(_campaign.chapter.army, 3))
	assert_false(_screen._confirm.disabled)
	assert_eq(_campaign.gold(), 0, "healing did not mint gold")
	assert_eq(_campaign.snapshot.estate.treasury.base_spends(), {})


func test_localized_narrow_blockage_keeps_muster_action_and_chart_usable() -> void:
	var locale := TranslationServer.get_locale()
	TranslationServer.set_locale("ru")
	await _open(_fixture(true, 0, true), "narrow")
	var window := tree.root
	var old_size := window.size
	var old_mode := window.content_scale_mode
	var old_aspect := window.content_scale_aspect
	var old_reference := window.content_scale_size
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	window.content_scale_size = Vector2i(1920, 1080)
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var action := _action()
	if action != null:
		for output: Vector2i in [Vector2i(740, 380), Vector2i(390, 844)]:
			window.size = output
			await frames(8)
			_screen.select_place("north_track")
			await frames(5)
			var view := _bounds(_screen).grow(1.0)
			var chart := _bounds(_screen._scroll).grow(1.0)
			assert_true(action.visible and view.encloses(_bounds(action)))
			assert_true(_bounds(action).size.x >= 43.9 and _bounds(action).size.y >= 43.9)
			assert_true(view.encloses(_bounds(_screen._route)))
			assert_false(_bounds(action).intersects(_bounds(_screen._route)))
			for node: String in _campaign.chapter.places():
				var pin := _screen.board.place_button(node)
				assert_true(
					pin.visible and chart.encloses(_bounds(pin)), "usable %s at %s" % [node, output]
				)
	window.content_scale_mode = old_mode
	window.content_scale_aspect = old_aspect
	window.content_scale_size = old_reference
	window.size = old_size
	TranslationServer.set_locale(locale)
	await frames(3)


func _bounds(control: Control) -> Rect2:
	return StrategicMapLook.window_transform(control) * Rect2(Vector2.ZERO, control.size)


func test_read_only_march_quotes_match_detached_owner_plan_across_fixed_route_matrix() -> void:
	var checked := 0
	for expanded: bool in [false, true]:
		for gold: int in [0, PRICE]:
			for fit: int in [0, 4]:
				var chapter := _fixture(expanded, gold, false)
				var survivors: CampaignState
				if fit > 0:
					survivors = chapter.prepare("river_watch")
					survivors.roster.clear()
					survivors.reinforce(chapter.db.get_unit(&"militia"))
					survivors.roster[0]["fit"] = fit
				var slot := "quote_%d_%d_%d" % [int(expanded), gold, fit]
				var campaign := StrategicCampaign.begin(chapter, RUN, slot, survivors)
				assert_true(campaign != null, slot)
				if campaign == null:
					continue
				var path := StoryCampaignCheckpoint.slot_path(RUN, slot)
				var signed := FileAccess.get_file_as_bytes(path)
				for target: String in chapter.places():
					if target == "west_fork":
						continue
					var quote := campaign.march_quote(target)
					assert_false(quote.is_empty())
					if quote.is_empty():
						continue
					var route: PackedStringArray = quote["route"]
					var prospective := StoryStrategicTransactions.plan(
						campaign.snapshot, chapter.army, route, str(quote["mission"])
					)
					assert_eq(
						DataConvert.to_bool(quote["ok"]),
						prospective != null,
						"%s %s" % [slot, target]
					)
					if prospective != null:
						var marches: Dictionary = prospective.turn.write()["armies"]
						var row: Dictionary = marches[chapter.army]
						assert_eq(PackedStringArray(row["route"] as Array), route.slice(1))
					checked += 1
				assert_eq(campaign.march_quote("unknown"), {})
				assert_eq(campaign.problem, "")
				var readback := StrategicCampaign.read_snapshot(chapter, RUN, slot)
				assert_true(readback != null and readback.write() == campaign.snapshot.write())
				assert_eq(FileAccess.get_file_as_bytes(path), signed)
	assert_eq(checked, 52)


func test_no_muster_or_money_wait_is_offered_for_an_uncontrolled_battle_post() -> void:
	await _open(_fixture(false, PRICE, false, true), "hostile")
	var before := _signed()
	_screen.select_place("river_post")
	await frames(3)
	var quote := _campaign.march_quote("river_post")
	assert_false(DataConvert.to_bool(quote.get("ok")))
	assert_eq(quote["readiness"]["stop_recruit"]["problem"], "base_unavailable")
	assert_true(_screen._confirm.disabled)
	assert_true(
		_screen._route.text.contains(
			tr("Replenishment unavailable at %s.") % tr(_campaign.chapter.place("river_post"))
		)
	)
	var action := _action()
	assert_true(action != null and not action.visible)
	assert_eq(_campaign.gold(), PRICE)
	assert_eq(_signed(), before)
