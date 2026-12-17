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

const TRACE := {
	"drum_keep": Vector2i(6624, 1158),
	"white_mill": Vector2i(1959, 1493),
	"brass_gate": Vector2i(7557, 1922),
}
const PROJECTILE := [
	"id",
	"source",
	"team",
	"kind",
	"launch",
	"arrive",
	"crit",
	"origin_x",
	"origin_y",
	"target_x",
	"target_y",
	"origin_height",
	"target_height",
	"arc_height",
]


## Ordinary step, tapping one exact GDS reference tick; no native/draw changes.
static func step(world: SimWorld, mission: String) -> Dictionary:
	var log := {}
	var gate: Vector2i = TRACE.get(mission, Vector2i.ZERO)
	if world.rng_seed != gate.x or world.tick + 1 != gate.y:
		world.step()
		return log
	log["armed"] = true
	var prior := Combat.diagnostic_launch_probe
	Combat.diagnostic_launch_probe = func(w: SimWorld, id: int, data: Dictionary) -> void:
		if w == world and w.tick == gate.y:
			log[id] = data
	world.step()
	Combat.diagnostic_launch_probe = prior
	return log


static func _projectile_row(words: PackedInt64Array, index: int) -> Dictionary:
	if words.size() < HEADER.size():
		return {}
	var sections := words[HEADER.size() - 1]
	var actors_at := HEADER.size() + 2 * sections
	if sections < 0 or actors_at >= words.size() or actors_at < HEADER.size():
		return {}
	var actor_count := words[actors_at]
	var projectiles_at := actors_at + 1 + actor_count * ACTOR.size()
	if actor_count < 0 or projectiles_at >= words.size() or projectiles_at <= actors_at:
		return {}
	var count := words[projectiles_at]
	var start := projectiles_at + 1
	var end := start + count * PROJECTILE.size()
	if count < 0 or end > words.size() or index < start or index >= end:
		return {}
	var column := (index - start) % PROJECTILE.size()
	var row := index - column
	return {
		"sections": sections,
		"actors": actor_count,
		"projectiles": count,
		"start": start,
		"column": PROJECTILE[column],
		"row": row,
		"id": words[row],
		"launch_tick": words[row + 4],
		"words": words.slice(row, row + PROJECTILE.size()),
	}


static func _exact_json_value(value: Variant) -> Variant:
	if value is Vector2:
		var v: Vector2 = value
		return Array(PackedFloat32Array([v.x, v.y]).to_byte_array().to_int32_array())
	if value is float:
		var scalar: float = value
		return str(PackedFloat64Array([scalar]).to_byte_array().to_int64_array()[0])
	if value is int:
		return str(value)
	if value is PackedInt64Array:
		var input: PackedInt64Array = value
		var out: Array[String] = []
		for word in input:
			out.append(str(word))
		return out
	if value is Dictionary:
		var fields: Dictionary = value
		var wire := {}
		for key: Variant in fields:
			wire[key] = _exact_json_value(fields[key])
		return wire
	return value


static func _projectile_context(
	left: PackedInt64Array, right: PackedInt64Array, index: int, log: Dictionary
) -> String:
	if log.get("armed") != true:
		return ""
	var gd := _projectile_row(left, index)
	var cpp := _projectile_row(right, index)
	if gd.is_empty() or cpp.is_empty():
		return ""
	var trace: Variant = log.get(gd["id"])
	return (
		JSON
		. stringify(
			_exact_json_value(
				{
					"godot": gd,
					"cpp": cpp,
					"godot_launch": trace,
					"format": "i64 decimal strings; vector components raw binary32",
				}
			)
		)
	)


static func describe(
	expected: PackedInt64Array, actual: PackedInt64Array, launch_log: Dictionary = {}
) -> String:
	var result := PackedStringArray(["sizes %d/%d" % [expected.size(), actual.size()]])
	for i in mini(expected.size(), actual.size()):
		if expected[i] == actual[i]:
			continue
		var field := _field(expected, i)
		result.append("%s @%d godot=%d cpp=%d" % [field, i, expected[i], actual[i]])
		if result.size() >= 7:
			break
	var summary := "; ".join(result)
	if launch_log.get("armed") == true:
		for i in mini(expected.size(), actual.size()):
			if expected[i] == actual[i]:
				continue
			var context := _projectile_context(expected, actual, i, launch_log)
			if not context.is_empty():
				summary += "; projectile " + context
			break
	return summary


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
