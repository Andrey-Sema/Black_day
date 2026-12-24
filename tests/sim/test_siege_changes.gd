extends TestCase
## SiegeChanges copies only what the C++ owner says changed. The same battle under the same
## random orders, once that way and once with the whole army written on every frame, must show
## the same world: every field of every soldier and squad, after every step.

const Changes = preload("res://src/core/siege_changes.gd")
const Lean = preload("res://tests/sim/lean_enemy.gd")
## Bookkeeping of the GDScript battle, not part of the picture.
const PRIVATE: PackedStringArray = ["soldier_dirty", "target_mirror", "anchor_grid", "grid_cell"]

var db: GameDB
var _names: Dictionary[Script, PackedStringArray] = {}


func before_each() -> void:
	db = Lean.load_db()


func after_each() -> void:
	Changes.enabled = true


func test_the_short_way_shows_the_same_storm() -> void:
	_compare("raven_keep", 5, 0, 700)


func test_the_short_way_shows_the_same_night_with_many_men() -> void:
	_compare("bellfoundry", 77, 300, 400)


func _compare(scene: String, seed_value: int, men: int, ticks: int) -> void:
	var short_way := _play(scene, seed_value, men, ticks, true)
	var whole := _play(scene, seed_value, men, ticks, false)
	assert_eq(short_way.size(), whole.size())
	for i in mini(short_way.size(), whole.size()):
		if short_way[i] != whole[i]:
			assert_eq(short_way[i], whole[i], "step %d" % i)
			return


func _play(
	scene: String, seed_value: int, men: int, ticks: int, short_way: bool
) -> PackedStringArray:
	Changes.enabled = short_way
	var monkey := OrderMonkey.new()
	assert_true(monkey.open(db, scene, seed_value, men), SiegeRefusal.text())
	var seen := PackedStringArray()
	monkey.after_step = func(world: SimWorld) -> void: seen.append(_picture(world))
	assert_eq(monkey.play(ticks), "")
	var frames := monkey.runner.live._view._changes.frames
	if short_way:
		assert_true(frames > seen.size() / 2, "%d short of %d" % [frames, seen.size()])
	else:
		assert_eq(frames, 0)
	return seen


## Per tick: a hash of the soldiers' fields, of the squads' fields and of the grid.
func _picture(world: SimWorld) -> String:
	var soldiers := 0
	for unit in world.units:
		soldiers = hash([soldiers, _fields(unit), unit.grid_cell])
		if unit.grid_cell != world.grid.cell_for(unit.pos):
			return "soldier %d is lost to the grid at tick %d" % [unit.id, world.tick]
	var squads := 0
	for squad in world.squads:
		var orders := []
		for order in squad.order_queue:
			orders.append(_fields(order))
		var men := []
		for unit in squad.members:
			men.append(unit.id)
		squads = hash([squads, _fields(squad), orders, men])
	return "tick %d men %d/%x squads %x" % [world.tick, world.units.size(), soldiers, squads]


func _fields(thing: RefCounted) -> Array:
	var script := thing.get_script() as Script
	if not _names.has(script):
		var names := PackedStringArray()
		for property in script.get_script_property_list():
			var plain := (property["type"] as int) not in [TYPE_OBJECT, TYPE_ARRAY, TYPE_NIL]
			if (property["usage"] as int) & PROPERTY_USAGE_SCRIPT_VARIABLE and plain:
				if str(property["name"]) in PRIVATE:
					continue
				names.append(str(property["name"]))
		_names[script] = names
	var out := []
	for field in _names[script]:
		out.append(thing.get(field))
	return out
