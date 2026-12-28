extends TestCase


func test_small_finger_jitter_is_a_tap_not_a_pan() -> void:
	var gesture := TouchGesture.new()
	var point := Vector2(100, 200)
	gesture.feed(contact(0, point, true), true)
	assert_eq(gesture.feed(drag(0, point + Vector2(7, 0)), true), TouchGesture.Kind.NONE)
	assert_eq(gesture.feed(contact(0, point + Vector2(7, 0), false), true), TouchGesture.Kind.TAP)
	assert_false(gesture.active())


func test_pan_does_not_turn_into_tap_after_finger_returns() -> void:
	var gesture := TouchGesture.new()
	var point := Vector2(100, 200)
	gesture.feed(contact(0, point, true), true)
	assert_eq(gesture.feed(drag(0, point + Vector2(50, 0)), true), TouchGesture.Kind.CAMERA)
	assert_eq(gesture.pan, Vector2(50, 0))
	assert_eq(gesture.feed(drag(0, point), true), TouchGesture.Kind.CAMERA)
	assert_eq(gesture.feed(contact(0, point, false), true), TouchGesture.Kind.NONE)


func test_pinch_suppresses_both_fingers_and_next_contact_works() -> void:
	var gesture := TouchGesture.new()
	gesture.feed(contact(1, Vector2(100, 200), true), true)
	gesture.feed(contact(2, Vector2(200, 200), true), true)
	assert_eq(gesture.feed(drag(2, Vector2(220, 200)), true), TouchGesture.Kind.CAMERA)
	assert_near(gesture.zoom, 1.2)
	assert_eq(gesture.feed(contact(2, Vector2(220, 200), false), true), TouchGesture.Kind.NONE)
	assert_eq(gesture.feed(drag(1, Vector2(150, 200)), true), TouchGesture.Kind.NONE)
	assert_eq(gesture.feed(contact(1, Vector2(150, 200), false), true), TouchGesture.Kind.NONE)
	gesture.feed(contact(1, Vector2.ZERO, true), true)
	assert_eq(gesture.feed(contact(1, Vector2.ZERO, false), true), TouchGesture.Kind.TAP)


func test_box_drag_and_cancellation() -> void:
	var gesture := TouchGesture.new()
	gesture.feed(contact(0, Vector2.ZERO, true))
	assert_eq(gesture.feed(drag(0, Vector2(60, 60))), TouchGesture.Kind.NONE)
	assert_eq(gesture.feed(contact(0, Vector2(60, 60), false)), TouchGesture.Kind.DRAG)
	gesture.feed(contact(0, Vector2.ZERO, true), true)
	var canceled := contact(0, Vector2.ZERO, false)
	canceled.canceled = true
	assert_eq(gesture.feed(canceled, true), TouchGesture.Kind.NONE)
	assert_false(gesture.active())
	gesture.feed(contact(0, Vector2.ZERO, true))
	gesture.reset()
	assert_eq(gesture.feed(contact(0, Vector2.ZERO, false)), TouchGesture.Kind.NONE)


func test_box_drag_returning_to_origin_is_not_a_tap() -> void:
	var gesture := TouchGesture.new()
	gesture.feed(contact(0, Vector2.ZERO, true))
	gesture.feed(drag(0, Vector2(80, 0)))
	gesture.feed(drag(0, Vector2.ZERO))
	assert_eq(gesture.feed(contact(0, Vector2.ZERO, false)), TouchGesture.Kind.NONE)


func test_fast_swipe_with_no_intermediate_drag_still_pans() -> void:
	var gesture := TouchGesture.new()
	gesture.feed(contact(0, Vector2.ZERO, true), true)
	var destination := Vector2(80, 0)
	assert_eq(gesture.feed(contact(0, destination, false), true), TouchGesture.Kind.CAMERA)
	assert_eq(gesture.pan, destination)
	assert_false(gesture.active())


func test_gui_first_contact_suppresses_tap_until_field_finger_lifts() -> void:
	var gesture := TouchGesture.new()
	var overlay := Vector2(200, 20)
	var field := Vector2(100, 200)
	gesture.feed(contact(0, overlay, true), true, false)
	assert_false(gesture.active(), "GUI contacts alone are not field gestures")
	gesture.feed(contact(1, field, true), true)
	assert_false(gesture.single_contact(), "no single-finger field preview")
	gesture.feed(contact(0, overlay, false), true, false)
	assert_eq(gesture.feed(contact(1, field, false), true), TouchGesture.Kind.NONE)
	gesture.feed(contact(1, field, true), true)
	assert_eq(gesture.feed(contact(1, field, false), true), TouchGesture.Kind.TAP)


static func contact(index: int, at: Vector2, pressed: bool) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = pressed
	return event


static func drag(index: int, at: Vector2) -> InputEventScreenDrag:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = at
	return event
