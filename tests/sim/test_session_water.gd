extends TestCase
## Walk the authored terrain under the public MOVE command, not precomputed
## waypoints. Verify that the detour really crosses the river or flies over it.

const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const GENERATION := 617
const C = SiegeSession.Command
const BANKS := [Rect2(1780, 0, 100, 210), Rect2(1780, 370, 100, 270)]
const DURATION := 1500


func _front(terrain: String, layout: String) -> Dictionary:
	return {
		"front":
		{
			"faction": "barons",
			"objective": "hold",
			"weather": "clear",
			"terrain": terrain,
			"layout": layout
		}
	}


func _match(w: SimWorld, owner: SiegeSession, recorder: RefCounted, label: String) -> bool:
	var expected: PackedInt64Array = recorder.call(&"capture", w, GENERATION)
	var actual := owner.snapshot()
	if actual == expected:
		return true
	for i in mini(actual.size(), expected.size()):
		if expected[i] != actual[i]:
			assert_true(
				false,
				"%s t%d [%d] expected %d, got %d" % [label, w.tick, i, expected[i], actual[i]]
			)
			return false
	assert_true(
		false, "%s t%d size expected %d, got %d" % [label, w.tick, expected.size(), actual.size()]
	)
	return false


func _walk(
	works: Dictionary,
	start: Vector2,
	dest: Vector2,
	kind: StringName,
	count: int,
	ticks: int,
	crosses: bool = true
) -> void:
	var db := GameDB.load_default(20)
	var spawns := [[&"militia", 0, Vector2(470, 510)], [kind, 1, start, count]]
	var owner := SiegeSession.start(db, 71, GENERATION, spawns, DURATION, false, works)
	var label := "%s %s x%d" % [works, kind, count]
	if owner == null:
		assert_true(false, label + " start")
		return
	var w := SimWorld.new(db, 71, BattleSetup.FIELD)
	w.native = null
	w.soldier_batch = null
	w.grid.target_mirror = null
	w.attacker_controlled = true
	w.siege = SiegeBattle.new(db.siege, w.bounds)
	w.siege.assault_end = DURATION
	if works.has("front"):
		w.front = Battlefront.new(db, works.front as Dictionary, false)
		w.front.install(w)
	else:
		var water := FrontWater.new(w.bounds)
		for area: Rect2 in works.water:
			water.add_area(area)
		water.install(w)
	for row: Array in spawns:
		var team: int = row[1]
		var facing := Vector2.RIGHT if team == 0 else Vector2.LEFT
		var group := w.spawn_squad(
			row[0] as StringName, team, row[2] as Vector2, facing, count if team == 1 else 1
		)
		group.stance = SimSquad.Stance.HOLD_GROUND
	var rec := Recorder.new()
	if not _match(w, owner, rec, label):
		return
	assert_true(w.queue_command(MoveCommand.create(w.tick + 1, PackedInt32Array([2]), dest)))
	var input := PackedInt64Array([C.MOVE, 2, int(dest.x), int(dest.y)])
	var over := false
	var sq := w.get_squad(2)
	for tick in ticks:
		if not owner.step(input):
			assert_true(false, label + " command refused %d" % tick)
			return
		input.clear()
		w.step()
		if not _match(w, owner, rec, label):
			return
		if w.water != null:
			for actor: SimUnit in sq.members:
				if w.water.wet(actor.pos, actor.def.radius):
					over = true
	assert_true(over == (kind == &"harpy"), label + " over water")
	if crosses:
		assert_true(sq.anchor.distance_to(dest) < 4, label + " not arrived %s" % sq.anchor)


func test_crossing_and_overflight() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	for kind: StringName in [&"militia", &"harpy"]:
		_walk({"water": BANKS}, Vector2(2200, 140), Vector2(1480, 140), kind, 3, 1370)


func test_authored_fronts() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	_walk(_front("ford", "plain"), Vector2(1550, 130), Vector2(1192, 130), &"militia", 1, 1170)
	_walk(_front("plain", "river"), Vector2(1550, 530), Vector2(1180, 530), &"militia", 1, 1170)
	_walk(_front("pass", "hill"), Vector2(1550, 110), Vector2(1192, 110), &"militia", 1, 1085)
	_walk(_front("port", "double"), Vector2(1550, 350), Vector2(1192, 350), &"militia", 1, 920)


func test_unsupported_fronts_refused() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var invalid := _front("ford", "hill")
	invalid.front.weather = "rain"
	var spawns := [[&"militia", 0, Vector2(470, 510)], [&"militia", 1, Vector2(1650, 130)]]
	for works: Dictionary in [
		invalid,
		{"water": []},
		{"water": [Rect2(1, 1, -2, 4)]},
		{"water": [Rect2(20, 20, 4, 4)], "front": {}},
		{"water": [1]}
	]:
		assert_true(SiegeSession.start(db, 71, GENERATION, spawns, DURATION, false, works) == null)


func test_wet_spawn_and_impossible_route() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	_walk({"water": BANKS}, Vector2(1860, 170), Vector2(2100, 220), &"militia", 3, 320)
	_walk(
		{"water": [Rect2(1780, 0, 100, 640)]},
		Vector2(2110, 170),
		Vector2(1580, 170),
		&"militia",
		1,
		100,
		false
	)


func test_river_gate_and_march_perimeter() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	for ring: bool in [false, true]:
		var works := _front("ford", "river")
		works.ring = ring
		var spawns := [[&"militia", 0, Vector2(560, 440)], [&"militia", 1, Vector2(1920, 490)]]
		var owner := SiegeSession.start(db, 71, GENERATION, spawns, DURATION, false, works)
		assert_true(owner != null)
		if owner == null:
			return
		var w := SimWorld.new(
			db, 71, db.siege.march_field(true, true) if ring else BattleSetup.FIELD
		)
		w.attacker_controlled = true
		w.siege = SiegeBattle.new(db.siege, w.bounds)
		w.siege.assault_end = DURATION
		w.front = Battlefront.new(db, works.front as Dictionary, false)
		w.front.install(w)
		for row: Array in spawns:
			var team: int = row[1]
			var group := w.spawn_squad(
				row[0] as StringName,
				team,
				row[2] as Vector2,
				Vector2.RIGHT if team == 0 else Vector2.LEFT,
				1
			)
			group.stance = SimSquad.Stance.HOLD_GROUND
		var gates := 0
		var rec := Recorder.new()
		for part in w.siege.fortress.segments:
			if not part.gate:
				continue
			gates += 1
			assert_true(
				w.queue_command(
					SiegeCommand.create(w.tick + 1, SiegeCommand.Action.OPEN_GATE, part.index)
				)
			)
			w.step()
			assert_true(owner.step(PackedInt64Array([C.OPEN, part.index])))
			if not _match(w, owner, rec, "river gate"):
				return
		assert_eq(gates, 2)


func test_focused_attack_crosses_the_ford() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var spawns := [[&"militia", 0, Vector2(1580, 155), 3], [&"swordsman", 1, Vector2(2070, 150), 3]]
	var owner := SiegeSession.start(db, 71, GENERATION, spawns, DURATION, false, {"water": BANKS})
	assert_true(owner != null)
	if owner == null:
		return
	var w := SimWorld.new(db, 71, BattleSetup.FIELD)
	w.native = null
	w.soldier_batch = null
	w.grid.target_mirror = null
	w.attacker_controlled = true
	w.siege = SiegeBattle.new(db.siege, w.bounds)
	w.siege.assault_end = DURATION
	var water := FrontWater.new(w.bounds)
	for area: Rect2 in BANKS:
		water.add_area(area)
	water.install(w)
	for row: Array in spawns:
		var team: int = row[1]
		var group := w.spawn_squad(
			row[0] as StringName,
			team,
			row[2] as Vector2,
			Vector2.RIGHT if team == 0 else Vector2.LEFT,
			3
		)
		group.stance = SimSquad.Stance.HOLD_GROUND
	assert_true(w.queue_command(AttackCommand.create(1, PackedInt32Array([2]), 1)))
	var recorder := Recorder.new()
	var contact := false
	for i in DURATION:
		assert_true(
			owner.step(PackedInt64Array([C.ATTACK, 2, 1, 0]) if i == 0 else PackedInt64Array())
		)
		w.step()
		if not _match(w, owner, recorder, "focus/ford"):
			return
		for actor in w.units:
			assert_true(not water.wet(actor.pos, actor.def.radius))
		for e in w.events:
			contact = contact or (e.type == SimEvent.Type.HIT and e.source_team == 1)
		if w.siege.winner != -1:
			break
	assert_true(contact)
