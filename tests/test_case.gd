class_name TestCase
extends RefCounted
## Minimal test base. Methods named test_* are run by tests/run_tests.gd.
## A test fails if any assert_* fails OR the engine logs a script error (checked by the runner).

var failures: PackedStringArray = []


func before_each() -> void:
	pass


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


## Loads the real game data once per test file.
func load_db() -> GameDB:
	var result := DataLoader.load_units_file(GameDB.UNITS_PATH, SimWorld.TICK_RATE)
	assert_empty(result.errors, "data errors:")
	var db := GameDB.new()
	db.units = result.defs
	return db
