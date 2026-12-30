extends TestCase
## Act 1 assaults won on the C++ owner from the campaign, played by the scripted assault player
## through SimCommand (tools/act1_play.gd, docs/ACT1_CPP.md): every battle on C++, validate,
## the owner's own replay, the victory recorded and the next scene begun.
const Play = preload("res://tools/act1_play.gd")
const Lean = preload("res://tests/sim/lean_enemy.gd")


func _assault(id: String) -> void:
	var db := GameDB.load_default(20)
	db.rules.director.siege_seconds = 0  # 900 seconds take it on the first day
	if id == "oak_barrier":
		# 0.41.0 takes it on the first day; the numbers of 0.40.0 need the later one under test.
		Lean.old_numbers(db)
	var scene: Play.Scene = Play.new(db).play(id)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_eq(scene.battles, 0)
		return
	assert_eq(scene.result, "C++")
	assert_true(scene.battles >= 2, "%s won on the first day" % id)


## A later day after the defenders' powder store blew up (the owner refused the whole day).
func test_watch_ford_is_won_after_the_powder_store_fell() -> void:
	_assault("watch_ford")


## The captain stands on the keep and takes the next attack-move there (the owner gave it a
## zero facing, which validate refuses).
func test_oak_barrier_is_won_with_orders_onto_the_keep() -> void:
	_assault("oak_barrier")
