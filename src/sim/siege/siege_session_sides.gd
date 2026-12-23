extends RefCounted
## Hands the C++ owner the rules of the columns that come at the northern and the southern
## wall (rules.json director.side_front_*, native/src/battle_sides.cpp). The GDScript
## simulator has no such columns.


static func due(w: SimWorld) -> bool:
	var rule := w.db.rules.director
	var d := w.commander
	return (
		d != null
		and not d.raid
		and rule.side_front_day > 0
		and d.camp_day >= rule.side_front_day
		and d.wave_count >= rule.side_front_wave
		and w.siege.fortress.west_march
		and w.water == null
	)


static func configure(kernel: Object, generation: int, w: SimWorld) -> bool:
	if not due(w):
		return true
	var rule := w.db.rules.director
	var data := PackedFloat64Array(
		[
			rule.side_front_wave - 1,
			rule.side_front_every,
			rule.side_front_think_ticks,
			rule.side_front_hold_ticks,
			float(rule.side_front_gain_percent) / 100.0,
			rule.side_front_turns,
			rule.side_front_catapults,
			rule.side_front_rams,
			rule.side_front_wait_percent,
			rule.side_front_wait_ticks
		]
	)
	return DataConvert.to_bool(kernel.call(&"side_fronts", generation, data))
