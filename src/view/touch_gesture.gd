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
var _gui_contacts: Dictionary[int, bool] = {}
var _multi: bool = false
var _panning: bool = false
var _exceeded_slop: bool = false


## True while a finger is on the screen.
func active() -> bool:
	return not points.is_empty()


func single_contact() -> bool:
	return not _multi and points.size() == 1


func last_point() -> Vector2:
	var point: Vector2 = points[points.keys()[0]]
	return point


func reset() -> void:
	points.clear()
	_gui_contacts.clear()
	_multi = false
	_panning = false
	_exceeded_slop = false


func feed(event: InputEvent, pan_single: bool = false, field_contact: bool = true) -> Kind:
	var touch := event as InputEventScreenTouch
	if touch != null:
		if not touch.pressed:
			_gui_contacts.erase(touch.index)
		if field_contact:
			return _touch(touch, pan_single)
		if touch.pressed:
			_gui_contacts[touch.index] = true
			_multi = _multi or not points.is_empty()
		else:
			# A world gesture released over a Control ends without an order.
			points.erase(touch.index)
		return Kind.NONE
	if event is InputEventScreenDrag:
		return _drag(event as InputEventScreenDrag, pan_single)
	return Kind.NONE


func _touch(event: InputEventScreenTouch, pan_single: bool) -> Kind:
	if event.pressed:
		if points.is_empty():
			_panning = false
			_exceeded_slop = false
			start = event.position
			_multi = not _gui_contacts.is_empty()
		points[event.index] = event.position
		_multi = _multi or points.size() > 1
		return Kind.NONE
	if not points.has(event.index):
		return Kind.NONE
	var previous: Vector2 = points[event.index]
	points.erase(event.index)
	if _multi or event.canceled:
		return Kind.NONE
	end = event.position
	var outside_slop := start.distance_to(end) >= TAP_DISTANCE
	if pan_single and (_panning or outside_slop):
		pan = end - (previous if _panning else start)
		zoom = 1.0
		return Kind.CAMERA if not pan.is_zero_approx() else Kind.NONE
	if outside_slop:
		return Kind.DRAG
	return Kind.NONE if _exceeded_slop else Kind.TAP


func _drag(event: InputEventScreenDrag, pan_single: bool) -> Kind:
	if not points.has(event.index):
		return Kind.NONE
	if points.size() == 1 and not _multi:
		var previous: Vector2 = points[event.index]
		_exceeded_slop = _exceeded_slop or start.distance_to(event.position) >= TAP_DISTANCE
		if pan_single and _exceeded_slop:
			pan = event.position - (previous if _panning else start)
			end = event.position
			zoom = 1.0
			_panning = true
			points[event.index] = event.position
			return Kind.CAMERA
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
