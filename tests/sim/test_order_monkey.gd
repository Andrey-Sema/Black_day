extends TestCase
## Orders that once stopped the C++ battle, and one long random run (tests/order_monkey.gd);
## tools/order_monkey.gd sweeps many more.

const Lean = preload("res://tests/sim/lean_enemy.gd")

var db: GameDB


func before_each() -> void:
	db = Lean.load_db()


## Two orders of one pause to the same squads. The line closed the ranks up, so the advance,
## checked against the old ranks, no longer fitted, and the whole battle stopped (0.36.0).
func test_an_order_spoilt_by_the_one_before_it_does_not_stop_the_battle() -> void:
	var monkey := OrderMonkey.new()
	assert_true(monkey.open(db, "bellfoundry", 104, 400), SiegeRefusal.text())
	var line := [16, 13, 29, 35, 7, 25, 11, 6, 49, 28, 38, 50, 9, 51, 47, 42, 12, 4]
	var right := [31, 9, 25, 6, 50, 24, 44, 52, 40, 17, 10, 11, 35, 18, 55, 19, 32, 51, 34]
	var centre := [41, 44, 28, 34, 42, 31, 27, 13, 47, 8, 7, 6, 26, 33, 45, 17, 11, 12, 1, 50]
	centre.append_array([2, 49, 9, 51, 5, 22, 48, 18, 29, 52, 36])
	var orders: Array[Dictionary] = [
		{"type": "form_line", "squad_ids": line, "start": [500, 490], "end": [500, 590]},
		{"type": "attack_move", "squad_ids": right, "point": [1270, 110], "arrangement": 3},
		{"type": "attack_move", "squad_ids": centre, "point": [1320, 650], "arrangement": 0},
	]
	for order in orders:
		order.merge({"tick": 1, "resize": true})
		assert_true(monkey.runner.queue_command(SimCommand.from_dict(order)), str(order["type"]))
	monkey.runner.start(20)
	monkey.runner.collect()
	assert_eq(monkey.runner.live.stopped, "")
	assert_eq(monkey.world.tick, 20)


## A routed squad came back to a stretch of wall next to one the enemy still held: the search
## for a place allowed it, the climb refused it, and the battle stopped at tick 2499 (0.36.0).
func test_a_squad_may_return_to_a_wall_the_enemy_holds_in_part() -> void:
	var monkey := OrderMonkey.new()
	var full := GameDB.load_default(SimWorld.TICK_RATE)
	assert_true(monkey.open(full, "salt_road", 211, 600), SiegeRefusal.text())
	assert_eq(monkey.play(2520), "")
	assert_true(
		monkey.world.tick >= 2500,
		"over at tick %d, winner %d" % [monkey.world.tick, monkey.runner.live.winner]
	)
	assert_true(monkey.taken.size() > 200, "orders were really given")
