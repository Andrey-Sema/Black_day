extends TestCase
## The pointer is asked of the display server once a frame (FramePointer): each ask is a round
## trip to the X server on Linux (docs/performance/FRAME_GAP.md).


func _moved_to(viewport: SubViewport, point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	viewport.push_input(motion)


func test_the_pointer_is_read_once_a_frame() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 300)
	tree.root.add_child(viewport)
	FramePointer.forget()
	_moved_to(viewport, Vector2(40, 30))
	assert_eq(FramePointer.in_viewport(viewport), Vector2(40, 30))
	_moved_to(viewport, Vector2(90, 70))
	assert_eq(viewport.get_mouse_position(), Vector2(90, 70), "the viewport saw the move")
	assert_eq(FramePointer.in_viewport(viewport), Vector2(40, 30), "same frame: no second ask")
	await frames(1)
	assert_eq(FramePointer.in_viewport(viewport), Vector2(90, 70), "a new frame asks again")
	_moved_to(viewport, Vector2(10, 20))
	FramePointer.forget()
	assert_eq(FramePointer.in_viewport(viewport), Vector2(10, 20), "forget() asks again")
	viewport.free()


func test_local_matches_the_engine_through_the_canvas_and_the_node() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 300)
	var parent := Node2D.new()
	parent.position = Vector2(13, -7)
	parent.rotation = 0.3
	var item := Node2D.new()
	item.position = Vector2(5, 11)
	item.scale = Vector2(1.0, 0.5)
	parent.add_child(item)
	viewport.add_child(parent)
	tree.root.add_child(viewport)
	viewport.canvas_transform = Transform2D(0.0, Vector2(2.0, 2.0), 0.0, Vector2(-50, 20))
	_moved_to(viewport, Vector2(123, 77))
	FramePointer.forget()
	var engine := item.get_local_mouse_position()
	assert_true(FramePointer.local(item).is_equal_approx(engine), "%s" % engine)
	viewport.free()
