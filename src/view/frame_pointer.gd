class_name FramePointer
extends RefCounted
## The pointer's place in the window, asked of the display server once a frame.
##
## Viewport.get_mouse_position() (and CanvasItem.get_local_mouse_position(), which calls it)
## asks the display server every time: on Linux/X11 a round trip to the X server, ~85 us
## under xvfb. The battle frame asked six times (camera, hover hint, camp preview, three in
## the battle's _draw); now it asks once and each caller maps the answer through its own
## transform, so a camera moved in between is still taken into account
## (docs/performance/FRAME_GAP.md).

static var _frame: int = -1
static var _viewport_id: int = 0
static var _at := Vector2.ZERO


## The pointer in [param viewport]'s coordinates, as Viewport.get_mouse_position(), read
## at most once a frame.
static func in_viewport(viewport: Viewport) -> Vector2:
	var frame := Engine.get_process_frames()
	var id := viewport.get_instance_id()
	if frame != _frame or id != _viewport_id:
		_frame = frame
		_viewport_id = id
		_at = viewport.get_mouse_position()
	return _at


## The pointer in [param item]'s own coordinates, as CanvasItem.get_local_mouse_position().
static func local(item: CanvasItem) -> Vector2:
	var to_local := item.get_global_transform_with_canvas().affine_inverse()
	return to_local * in_viewport(item.get_viewport())


## Forgets this frame's answer: for the rare caller that moved the pointer itself
## (Viewport.warp_mouse) and reads it again in the same frame.
static func forget() -> void:
	_frame = -1
