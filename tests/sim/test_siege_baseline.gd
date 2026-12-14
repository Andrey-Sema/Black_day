extends TestCase

const Scenario = preload("res://tools/profile_sim.gd")
const Snapshot = preload("res://tools/siege_baseline/snapshot.gd")


func test_siege_fixture_breaks_walls_through_garrison_rules() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := Scenario._siege(db, Scenario._army(db, 300))
	assert_eq(Scenario.SIEGE_VERSION, 2)
	assert_eq(world.units.size(), 600)
	assert_empty(world.validate())
	for piece in world.siege.fortress.segments:
		if piece.index % 4 == 0:
			assert_eq(piece.hp, 0)
	world.step()
	assert_empty(world.validate())
	assert_true(world.soldier_batch == null)


func test_subpixel_change_and_first_row_loss_are_visible() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := Scenario._siege(db, Scenario._army(db, 25))
	var a := Snapshot.capture(world)
	assert_true(Snapshot.difference(a, Snapshot.capture(world)).is_empty())
	var u := world.units[0]
	var old := world.checksum()
	u.pos.x += 0.0001
	assert_eq(old, world.checksum())
	var mismatch := Snapshot.difference(a, Snapshot.capture(world))
	assert_eq(mismatch.get("id"), u.id)
	assert_eq(mismatch.get("field"), "pos")
	var b := a.duplicate(true)
	var rows: Array = b["unit"]
	rows.pop_back()
	assert_eq(Snapshot.difference(a, b).get("field"), "row_count")
