class_name WallCorners
extends RefCounted
## Which wall modules stand close enough to a module of another wall, round a corner, for their
## soldiers to be in each other's way. The castle's own walls never move, so the answer is
## worked out once a module; looking at every manned module for every single place took most of
## a morning's rebuild.

var _centers := PackedVector2Array()
## How far a module's own places lie from its middle.
var _reaches := PackedFloat32Array()
## Every place of the castle's walls by its number (module * MODULE_POSITIONS + place).
var _places := PackedVector2Array()
var _near: Dictionary[int, PackedInt32Array] = {}


func _init(wall: SiegeFortress) -> void:
	var total := wall.segments.size() + (wall.ring.pieces.size() if wall.ring != null else 0)
	for id in total:
		var section := wall.segment(id)
		var center := wall.center(section)
		var reach := 0.0
		for i in WallPlaces.MODULE_POSITIONS:
			var spot := WallPlaces.module_slot(wall, section, i)
			_places.append(spot)
			reach = maxf(reach, center.distance_to(spot))
		_centers.append(center)
		_reaches.append(reach)


## The fortress is passed in, not kept: it owns this object.
func place(wall: SiegeFortress, seat: int) -> Vector2:
	if seat >= 0 and seat < _places.size():
		return _places[seat]
	return WallPlaces.module_slot(
		wall, wall.segment(seat / WallPlaces.MODULE_POSITIONS), seat % WallPlaces.MODULE_POSITIONS
	)


## Those of the modules in [param manned] (its keys) round a corner that may crowd module
## [param id]. Walks on field walls come and go with the player's building: always looked at.
func crowding(wall: SiegeFortress, id: int, manned: Dictionary) -> PackedInt32Array:
	var found := PackedInt32Array()
	var own := id < _centers.size()
	if own:
		for other in _neighbours(wall, id):
			if manned.has(other):
				found.append(other)
		if wall.field_walks == null:
			return found
	for other: int in manned:
		if not own or other >= FieldRamparts.BASE:
			found.append(other)
	return found


func _neighbours(wall: SiegeFortress, id: int) -> PackedInt32Array:
	if _near.has(id):
		return _near[id]
	var near := PackedInt32Array()
	var section := wall.segment(id)
	var center := _centers[id]
	var room := _reaches[id] + WallPlaces.CORNER_CLEARANCE + 1.0
	for other in _centers.size():
		var reach := room + _reaches[other]
		if center.distance_squared_to(_centers[other]) > reach * reach:
			continue
		if not wall.same_run(section, wall.segment(other)):
			near.append(other)
	_near[id] = near
	return near
