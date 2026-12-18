extends TestCase


func test_crowded_bubbles_clear_the_hint_and_each_other_after_edge_clamping() -> void:
	var screen := Rect2(10, 10, 620, 400)
	var hud := Rect2(152, 10, 300, 85)
	var occupied: Array[Rect2] = [hud]
	var size := Vector2(162, 48)
	var anchor := Vector2(320, 83)
	for index in 5:
		var placed := TalkLayout.place(anchor + Vector2(index * 4, 0), size, screen, occupied)
		assert_true(placed.has_area())
		assert_true(screen.encloses(placed))
		assert_true(TalkLayout.clear(placed.grow(2), occupied))
		occupied.append(placed)


func test_a_full_view_leaves_no_place_for_low_priority_bubbles() -> void:
	var screen := Rect2(10, 10, 220, 108)
	var occupied: Array[Rect2] = [Rect2(10, 10, 220, 55)]
	var first := TalkView.Bubble.new()
	first.priority = 8
	var second := TalkView.Bubble.new()
	second.priority = 2
	assert_true(TalkView._before(first, second))
	var placed := TalkLayout.place(Vector2(120, 110), Vector2(170, 45), screen, occupied)
	assert_true(placed.has_area())
	occupied.append(placed)
	var next := TalkLayout.place(Vector2(120, 110), Vector2(170, 45), screen, occupied)
	assert_false(next.has_area())


func test_pointers_do_not_cross_hud_rectangles() -> void:
	var occupied: Array[Rect2] = [Rect2(40, 30, 80, 40)]
	assert_false(TalkLayout.pointer_clear(Vector2(20, 50), Vector2(145, 50), occupied))
	assert_true(TalkLayout.pointer_clear(Vector2(20, 18), Vector2(145, 18), occupied))
	assert_true(TalkLayout.pointer_clear(Vector2(20, 20), Vector2(145, 32), occupied))


func test_layout_prefers_ground_beside_a_crowd() -> void:
	var bounds := Rect2(0, 0, 680, 420)
	var anchor := Vector2(320, 200)
	var size := Vector2(155, 55)
	var empty := TalkLayout.place(anchor, size, bounds, [])
	var crowd: Dictionary[Vector2i, bool] = {}
	for x in range(7, 13):
		for y in range(4, 7):
			crowd[Vector2i(x, y)] = true
	var shifted := TalkLayout.place(anchor, size, bounds, [], crowd)
	assert_true(shifted.has_area())
	assert_true(shifted.position.distance_to(empty.position) >= size.y)


func test_reserved_panels_follow_the_visible_hud_scale() -> void:
	var overlay := Control.new()
	var panel := Panel.new()
	tree.root.add_child(overlay)
	overlay.add_child(panel)
	overlay.position = Vector2(100, 50)
	overlay.scale = Vector2.ONE * 1.3
	panel.position = Vector2(10, 20)
	panel.size = Vector2(100, 50)
	var areas: Array[Rect2] = []
	BattleHud._add_chatter_area(areas, panel)
	assert_eq(areas.size(), 1)
	assert_true(areas[0].is_equal_approx(Rect2(113, 76, 130, 65)))
	panel.hide()
	areas.clear()
	BattleHud._add_chatter_area(areas, panel)
	assert_true(areas.is_empty())
	overlay.free()


func test_hint_pointer_leaves_space_beside_its_line_and_reserves_the_marker() -> void:
	var areas := Tutorial.pointer_areas(Transform2D.IDENTITY, Vector2(20, 20), Vector2(220, 120))
	assert_false(TalkLayout.clear(Rect2(108, 64, 15, 12), areas))
	assert_false(TalkLayout.clear(Rect2(228, 135, 14, 12), areas))
	assert_true(TalkLayout.clear(Rect2(42, 90, 50, 30), areas))


func test_rough_dialogue_is_a_visual_opt_in_and_clears_on_revoke() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var field := Rect2(0, 0, 2200, 1200)
	var world := SimWorld.new(db, 36, field)
	var view := TalkView.new()
	tree.root.add_child(view)
	var options := GameOptions.new()
	options.talk_voices = false
	options.talk_meta = false
	var normal := "I milked both cows before I left. Habit, I suppose."
	var rough := "I milked both bloody cows before I left. As if I'd be back by supper."
	var event := SimEvent.new()
	event.type = SimEvent.Type.TALK
	event.wink = true
	event.line = "The wink should be hidden."
	event.plain = normal
	event.priority = 10
	event.from = Vector2(400, 400)
	var messages: Array[SimEvent] = [event]
	var baseline := world.checksum()
	view.configure(options)
	view.events(messages, world, field)
	assert_eq(" ".join(view.bubbles[0].lines), view.tr(normal), "default is clean")
	options.profane_dialogue = true
	view.configure(options)
	view.events(messages, world, field)
	assert_eq(" ".join(view.bubbles[0].lines), view.tr(rough), "only the visible line changes")
	options.profane_dialogue = false
	view.configure(options)
	assert_true(view.bubbles.is_empty(), "no rough text remains on screen")
	view.events(messages, world, field)
	assert_eq(" ".join(view.bubbles[0].lines), view.tr(normal))
	assert_eq(event.plain, normal, "the simulation keeps the canonical event")
	assert_eq(world.checksum(), baseline, "substitution changes neither gameplay nor replay")
	view.free()


func test_crowd_cells_match_both_samples_at_edges_and_between_ticks() -> void:
	var bounds := Rect2(10, 10, 640, 360)
	var drawn: Dictionary[int, Vector2] = {
		1: Vector2(10, 10), 2: Vector2(650, 60), 3: Vector2(25, 370), 4: Vector2(9, 75)
	}
	for i in 96:
		drawn[i + 5] = Vector2(32 * (i % 20), 32 * (i % 10) + 25.9)
	for zoom: float in [0.72, 1.0, 1.5]:
		for shift: Vector2 in [Vector2.ZERO, Vector2(0.01, -0.01), Vector2(-700, 0)]:
			var canvas := Transform2D.IDENTITY.scaled(Vector2.ONE * zoom)
			canvas.origin = shift
			var height := TalkView.HEAD * canvas.y.length()
			var expected: Dictionary[Vector2i, bool] = {}
			for foot: Vector2 in drawn.values():
				var at := canvas * foot
				if bounds.has_point(at):
					expected[TalkLayout.cell_of(at - Vector2(0, height * 0.35))] = true
					expected[TalkLayout.cell_of(at - Vector2(0, height * 0.7))] = true
			assert_eq(TalkLayout.crowd_cells(drawn, canvas, bounds, height), expected)
	assert_true(TalkLayout.crowd_cells({}, Transform2D.IDENTITY, bounds, TalkView.HEAD).is_empty())


func test_equal_scores_keep_the_first_free_lane() -> void:
	var anchor := Vector2(320, 200)
	var size := Vector2(100, 80)
	var bounds := Rect2(0, 0, 640, 400)
	var occupied: Array[Rect2] = [Rect2(318, 145, 4, 4)]
	var placed := TalkLayout.place(anchor, size, bounds, occupied)
	assert_true(placed.position.is_equal_approx(Vector2(270 - 106 * 0.67, 114)))
