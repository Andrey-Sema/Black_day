extends TestCase
## Presentation reads are not simulation steps; the same native state gives the same row payloads.

const Bench = preload("res://tools/bench_display_publication.gd")
const GEN: int = 71318
const ROWS: Array[String] = [
	"actors",
	"roster",
	"squads",
	"intents",
	"stances",
	"postures",
	"pending",
	"frontages",
	"modules",
	"path",
	"wall_walks",
	"sections",
	"towers",
	"machines",
	"traps",
	"projectiles",
	"salvos",
	"corpses"
]
const DELTAS: Array[String] = [
	"actor_gone",
	"actor_facts",
	"actor_moves",
	"actor_places",
	"actor_steps",
	"actor_guards",
	"squad_changes"
]


func test_small_and_large_native_publication_reads_are_stable() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for count: int in [100, 2500]:
		_check(db, count)


func _check(db: GameDB, count: int) -> void:
	var spawns: Array = Bench.fixture(db, count)
	var owner := SiegeSession.start(db, 71, GEN, spawns, 400, true)
	if owner == null:
		fail("native display fixture refused %d actors" % count)
		return
	assert_eq(owner._native.call(&"display_open", GEN), true)
	var before := owner.snapshot()
	var first := _state(owner)
	var actors: PackedFloat64Array = first.get("actors", PackedFloat64Array())
	var squads: PackedFloat64Array = first.get("squads", PackedFloat64Array())
	var roster: PackedFloat64Array = first.get("roster", PackedFloat64Array())
	assert_eq(actors.size(), count * 23)
	assert_eq(squads.size(), spawns.size() * 26)
	assert_eq(roster.size(), spawns.size() * 4)
	_same_tick(first, _state(owner))
	assert_true(owner.snapshot() == before)
	if not owner.step():
		fail("native tick refused for %d actors" % count)
		return
	var moved := _state(owner)
	assert_eq(moved.get("tick"), 1)
	var after := owner.snapshot()
	_same_tick(moved, _state(owner))
	assert_true(owner.snapshot() == after)


func _state(owner: SiegeSession) -> Dictionary:
	var packet: Dictionary = owner._native.call(&"display_state", GEN)
	return packet


func _same_tick(first: Dictionary, second: Dictionary) -> void:
	assert_eq(second.get("base"), first.get("serial"))
	assert_eq(second.get("tick"), first.get("tick"))
	assert_eq(second.get("orders_same"), true)
	for key: String in ROWS:
		assert_eq(second.has(key), first.has(key))
		if first.has(key):
			var before: PackedFloat64Array = first[key]
			var after: PackedFloat64Array = second[key]
			assert_true(before == after, "identical " + key)
	for key: String in DELTAS:
		var rows: Variant = second.get(key)
		assert_true(rows is PackedInt32Array or rows is PackedVector2Array)
		# Variants are typed before calling size().
		if rows is PackedInt32Array:
			assert_true((rows as PackedInt32Array).is_empty(), key)
		elif rows is PackedVector2Array:
			assert_true((rows as PackedVector2Array).is_empty(), key)
