class_name BattleCamera
extends Camera2D
## Tactical camera in projected battlefield coordinates.

const EDGE_ZONE: float = 24.0
const PAN_SPEED: float = 900.0
## Far enough to see the whole field and its countryside; further out the view showed past the
## woods into the empty map.
const MIN_ZOOM: float = 0.4
const MAX_ZOOM: float = 3.0

var field: Rect2


func frame_gate(wall: SiegeFortress, defending: bool) -> void:
	zoom = Vector2(1.05, 1.05)
	var inset := 126.0 if defending else 75.0
	center_on(BattleSpace.project(wall.center(wall.segments[wall.gate_index])) - Vector2(inset, 0))


func center_on(point: Vector2) -> void:
	position = point.clamp(field.position, field.end)
	force_update_scroll()


func pan(delta: float, at_edges: bool) -> void:
	var direction := Vector2(
		Input.get_axis(&"pan_left", &"pan_right"), Input.get_axis(&"pan_up", &"pan_down")
	)
	if at_edges and get_window().has_focus() and DisplayServer.get_name() != "headless":
		var mouse := FramePointer.in_viewport(get_viewport())
		var viewport := get_viewport_rect()
		if viewport.has_point(mouse):
			direction += Vector2(
				_edge_axis(mouse.x - viewport.position.x, viewport.size.x),
				_edge_axis(mouse.y - viewport.position.y, viewport.size.y)
			)
	if not direction.is_zero_approx():
		center_on(position + direction.limit_length() * PAN_SPEED * delta / zoom.x)


func zoom_at(point: Vector2, factor: float) -> void:
	var before := get_canvas_transform().affine_inverse() * point
	zoom = Vector2.ONE * clampf(zoom.x * factor, MIN_ZOOM, MAX_ZOOM)
	force_update_scroll()
	var after := get_canvas_transform().affine_inverse() * point
	center_on(position + before - after)


func visible_area() -> Rect2:
	return get_canvas_transform().affine_inverse() * get_viewport_rect()


func _edge_axis(coordinate: float, extent: float) -> float:
	if coordinate < EDGE_ZONE:
		return -1.0
	if coordinate > extent - EDGE_ZONE:
		return 1.0
	return 0.0
