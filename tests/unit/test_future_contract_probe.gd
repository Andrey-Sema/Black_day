extends TestCase
const Probe = preload("res://tools/qa/future_contract_probe.gd")


func test_projection_changes_only_act_envelope_in_memory() -> void:
	var current := StoryCatalog.new()
	current.act_opponents = PackedStringArray(["local_lord"])
	var raw := {
		"act_opponents": ["local_lord", "imperial_king", "field_marshal"],
		"entries":
		[
			{"id": "old_ford", "act": 3, "seed": 274, "terrain": "ford"},
			{"id": "explicit_castle", "act": 2, "castle": 6, "seed": 314, "budget": 1600},
		],
	}
	var unchanged := raw.duplicate(true)
	var projected := Probe.project(raw, current)
	assert_eq(raw, unchanged, "do not mutate the input catalog")
	if StoryCatalog.ACT_COUNT != 1:
		assert_true(projected.is_empty())
		return
	assert_eq(projected["act_opponents"], ["local_lord"])
	var rows: Array = projected["entries"]
	assert_eq(rows[0], {"id": "old_ford", "act": 1, "castle": 3, "seed": 274, "terrain": "ford"})
	assert_eq(
		rows[1], {"id": "explicit_castle", "act": 1, "castle": 6, "seed": 314, "budget": 1600}
	)


func test_plain_native_admission_does_not_cover_an_omitted_front() -> void:
	var row := {
		"admission": "admitted",
		"castle": 3,
		"actual_castle": 1,
		"declared_front": {"terrain": "ford", "objective": "gates"},
		"water": false,
	}
	assert_eq(Probe.feature_gaps(row).size(), 3)
	row["actual_castle"] = 3
	row["front"] = {"terrain": "ford", "objective": "gates"}
	row["water"] = true
	assert_empty(Probe.feature_gaps(row))
	row["front"] = {"terrain": "ford", "objective": "hold"}
	assert_true("objective" in Probe.feature_gaps(row)[0])
