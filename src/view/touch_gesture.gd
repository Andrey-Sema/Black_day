class_name TouchGesture
extends RefCounted
## Converts screen events into single-finger battlefield orders and two-finger camera gestures.

enum Kind { NONE, TAP, DRAG, CAMERA }

const TAP_DISTANCE: float = 14.0

var points: Dictionary[int, Vector2] = {}
var start := Vector2.ZERO
var selection_start := Vector2.ZERO
var end := Vector2.ZERO
var pan := Vector2.ZERO
var zoom: float = 1.0
var _multi: bool = false


## True while a finger is on the screen.
func active() -> bool:
	return not points.is_empty()


func feed(event: InputEvent) -> Kind:
	if event is InputEventScreenTouch:
		return _touch(event as InputEventScreenTouch)
	if event is InputEventScreenDrag:
		return _drag(event as InputEventScreenDrag)
	return Kind.NONE


func _touch(event: InputEventScreenTouch) -> Kind:
	if event.pressed:
		if points.is_empty():
			start = event.position
			_multi = false
		points[event.index] = event.position
		_multi = _multi or points.size() > 1
		return Kind.NONE
	if not points.has(event.index):
		return Kind.NONE
	points.erase(event.index)
	if _multi or event.canceled:
		return Kind.NONE
	end = event.position
	return Kind.TAP if start.distance_to(end) < TAP_DISTANCE else Kind.DRAG


func _drag(event: InputEventScreenDrag) -> Kind:
	if not points.has(event.index):
		return Kind.NONE
	if points.size() != 2:
		points[event.index] = event.position
		return Kind.NONE
	var ids := points.keys()
	var other: Vector2 = points[ids[1] if ids[0] == event.index else ids[0]]
	var before: Vector2 = points[event.index]
	var after := event.position
	points[event.index] = after
	pan = (after - before) * 0.5
	end = (after + other) * 0.5
	zoom = clampf(after.distance_to(other) / maxf(10.0, before.distance_to(other)), 0.80, 1.25)
	return Kind.CAMERA
