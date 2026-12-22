class_name TestCase
extends RefCounted
## Minimal test base. Methods named test_* are run by tests/run_tests.gd.
## A test fails if any assert_* fails OR the engine logs a script error (checked by the runner).

const UNIT_HEADER: String = (
	"id,branch,tier,role,max_hp,armor,speed,radius,damage,damage_type,armor_pierce,"
	+ "attack_range,attack_interval,sight_range,projectile,projectile_speed,spread,"
	+ "melee_damage,charge_bonus,squad_size,ranks,cost_gold,morale,tags,bonus_vs\n"
)

## Marker for an error a test provokes on purpose; tools/run_tests.sh ignores such lines.
const EXPECTED_ERROR: String = "EXPECTED_IN_TEST"

var failures: PackedStringArray = []
## The running scene tree, for tests that need nodes and frames.
var tree: SceneTree


func before_each() -> void:
	pass


## Releases scene nodes or restores global state after a test, even after a failed assertion.
## The runner waits for cleanup that takes frames before starting the next test.
func after_each() -> void:
	pass


## Lets [param count] frames run (processing, physics and drawing of nodes in the tree).
func frames(count: int) -> void:
	for i in count:
		await tree.process_frame


func fail(message: String) -> void:
	failures.append(message)


func assert_true(condition: bool, message: String = "expected true") -> void:
	if not condition:
		fail(message)


func assert_false(condition: bool, message: String = "expected false") -> void:
	if condition:
		fail(message)


func assert_eq(actual: Variant, expected: Variant, message: String = "") -> void:
	if typeof(actual) != typeof(expected) or actual != expected:
		fail("%s expected <%s> got <%s>" % [message, expected, actual])


func assert_near(
	actual: float, expected: float, epsilon: float = 0.0001, message: String = ""
) -> void:
	if absf(actual - expected) > epsilon:
		fail("%s expected %s±%s got %s" % [message, expected, epsilon, actual])


func assert_empty(errors: PackedStringArray, message: String = "") -> void:
	if not errors.is_empty():
		fail("%s %s" % [message, "\n    ".join(errors)])


## Builds a database from inline CSV rows (without header) for scenario tests.
func make_db(rows: String) -> GameDB:
	var result := DataLoader.parse_units_csv(UNIT_HEADER + rows, "inline", SimWorld.TICK_RATE)
	assert_empty(result.errors, "inline data errors:")
	var db := GameDB.new()
	db.units = result.defs
	db.rules = load_rules()
	return db


## The real data/rules.json (gameplay characteristics outside the unit table).
func load_rules() -> RulesCatalog:
	var rules := RulesCatalog.load_default(SimWorld.TICK_RATE)
	assert_empty(rules.errors, "rules errors:")
	return rules


## Loads the real game data once per test file.
func load_db() -> GameDB:
	var result := DataLoader.load_units_file(GameDB.UNITS_PATH, SimWorld.TICK_RATE)
	assert_empty(result.errors, "data errors:")
	var db := GameDB.new()
	db.units = result.defs
	db.rules = load_rules()
	return db
