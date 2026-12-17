extends RefCounted
## Describe the first failing checked snapshot without relaxing equality.
const HEADER := [
	"version",
	"generation",
	"tick",
	"rng",
	"winner",
	"phase",
	"night_end",
	"gate_open",
	"grate_up",
	"keep_hp",
	"keep_held",
	"night_repair",
	"powder_hp",
	"powder_heat",
	"wall_count"
]
const ACTOR := [
	"id",
	"team",
	"hp",
	"max_hp",
	"group",
	"x",
	"y",
	"z",
	"vx",
	"vy",
	"target",
	"run",
	"still",
	"cooldown",
	"engaged",
	"state",
	"squad",
	"anchor_x",
	"anchor_y",
	"facing_x",
	"facing_y",
	"target_squad",
	"thought_tick",
	"updated_pass",
	"think_now",
	"settled",
	"contact_until",
	"shock",
	"fire_mode",
	"mode",
	"order",
	"previous_x",
	"previous_y",
	"slow_until",
	"slow_factor"
]


static func describe(expected: PackedInt64Array, actual: PackedInt64Array) -> String:
	var result := PackedStringArray(["sizes %d/%d" % [expected.size(), actual.size()]])
	for i in mini(expected.size(), actual.size()):
		if expected[i] == actual[i]:
			continue
		var field := _field(expected, i)
		result.append("%s @%d godot=%d cpp=%d" % [field, i, expected[i], actual[i]])
		if result.size() >= 7:
			break
	return "; ".join(result)


static func _field(words: PackedInt64Array, index: int) -> String:
	if index < HEADER.size():
		return HEADER[index]
	var actor_count_index := HEADER.size() + 2 * words[HEADER.size() - 1]
	if actor_count_index < HEADER.size() or actor_count_index >= words.size():
		return "unmapped"
	if index < actor_count_index:
		return "wall.hp" if (index - HEADER.size()) % 2 == 0 else "wall.heat"
	if index == actor_count_index:
		return "actor_count"
	var relative := index - actor_count_index - 1
	var slot := relative % ACTOR.size()
	var actor_start := index - slot
	if actor_start >= actor_count_index + 1 + words[actor_count_index] * ACTOR.size():
		return "post_actor_state"
	return "actor[%d].%s" % [words[actor_start], ACTOR[slot]]
