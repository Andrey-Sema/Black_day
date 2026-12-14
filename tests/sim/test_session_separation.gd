extends TestCase
## Do not compare the owner against its own native search: the expected world
## explicitly uses the GDScript fallback, including the four-tick push queues.

const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const GENERATION := 417


func _check(spawns: Array, steps: int) -> void:
	var db := GameDB.load_default(20)
	var owner := SiegeSession.start(db, 71, GENERATION, spawns, 400, false)
	assert_true(owner != null)
	if owner == null:
		return
	var w := SimWorld.new(db, 71, BattleSetup.FIELD)
	w.native = null
	w.attacker_controlled = true
	w.siege = SiegeBattle.new(db.siege, w.bounds)
	w.siege.assault_end = 400
	for row: Array in spawns:
		var team: int = row[1]
		var facing := Vector2.RIGHT if team == 0 else Vector2.LEFT
		var count: int = row[3] if row.size() == 4 else 1
		var group := w.spawn_squad(row[0] as StringName, team, row[2] as Vector2, facing, count)
		group.stance = SimSquad.Stance.HOLD_GROUND
	var recorder := Recorder.new()
	var pushed := false
	for i in steps:
		w.step()
		if not owner.step():
			assert_true(false, "native rejected t%d" % w.tick)
			return
		var expected := recorder.capture(w, GENERATION)
		var actual := owner.snapshot()
		if expected != actual:
			for j in mini(expected.size(), actual.size()):
				if expected[j] != actual[j]:
					assert_true(
						false, "t%d [%d] expected %d, got %d" % [w.tick, j, expected[j], actual[j]]
					)
					return
			assert_true(false, "t%d size %d expected %d" % [w.tick, actual.size(), expected.size()])
			return
		for b in w.units:
			pushed = pushed or b.shoved != Vector2.ZERO
	assert_true(pushed)


func test_session_pushes_drain_and_respect_bounds_and_wall() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var wall := SiegeBattle.new(db.siege, BattleSetup.FIELD).fortress
	var at := wall.face(wall.segments[1], 0, db.units[&"militia"].radius + 0.25)
	var enemy := [&"militia", 1, Vector2(2150, 160)]
	for p: Vector2 in [Vector2(190, 190), Vector2(0.25, 190), at]:
		_check([[&"militia", 0, p], [&"militia", 0, p], enemy], 12)


func test_session_pushes_limit_contacts_in_id_order() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var crowd: Array = []
	for i in 14:
		crowd.append([&"militia", 0, Vector2(510.0 + float(i % 5), 508.0 + float(i % 7))])
	crowd.append([&"militia", 1, Vector2(2200, 190)])
	_check(crowd, 1)
