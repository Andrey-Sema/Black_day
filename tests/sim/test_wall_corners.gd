extends TestCase
## WallCorners: the modules that crowd one another round a corner, worked out once a castle
## (playtest 0.34.0: hiring with a manned wall froze the morning for a tenth of a second).

var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func test_neighbours_match_the_full_look_in_every_castle() -> void:
	var crowded := 0
	var acts: Array[int] = [0]
	for act: int in _db.siege.castles:
		acts.append(act)
	for act in acts:
		var wall := SiegeBattle.new(_db.siege, _db.siege.march_field(true, true)).fortress
		assert_true(wall.corners != null, "asked for before the castle has its shape")
		wall.reshape(_db.siege, act)
		var total := wall.segments.size() + wall.ring.pieces.size()
		var manned: Dictionary[int, bool] = {}
		var centers := PackedVector2Array()
		for id in total:
			manned[id] = true
			centers.append(wall.center(wall.segment(id)))
			for i in WallPlaces.MODULE_POSITIONS:
				var seat := id * WallPlaces.MODULE_POSITIONS + i
				var spot := WallPlaces.module_slot(wall, wall.segment(id), i)
				if wall.corners.place(wall, seat) != spot:
					fail("castle %d, place %d is stale" % [act, seat])
		for id in total:
			var near := wall.corners.crowding(wall, id, manned)
			for other in total:
				if wall.same_run(wall.segment(id), wall.segment(other)):
					continue
				if centers[id].distance_to(centers[other]) > 400.0:
					continue  # no module is half as wide
				if not _touch(wall, id, other):
					continue
				crowded += 1
				if not near.has(other):
					fail("castle %d: module %d misses %d" % [act, id, other])
	assert_true(crowded > 0, "some castle has two walls' places round one corner")


static func _touch(wall: SiegeFortress, a: int, b: int) -> bool:
	for i in WallPlaces.MODULE_POSITIONS:
		var from := WallPlaces.module_slot(wall, wall.segment(a), i)
		for k in WallPlaces.MODULE_POSITIONS:
			var to := WallPlaces.module_slot(wall, wall.segment(b), k)
			if from.distance_to(to) < WallPlaces.CORNER_CLEARANCE:
				return true
	return false
