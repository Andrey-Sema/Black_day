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


## Squads each of two columns must afford for a side wave to attack both walls at once; 0 when
## this day's side waves keep to one wall.
static func pair_squads(w: SimWorld) -> int:
	var rule := w.db.rules.director
	var paired := rule.side_front_pair_day > 0 and w.commander.camp_day >= rule.side_front_pair_day
	return rule.side_front_pair_squads if paired else 0


## Whether [param gold], the second front's part of a wave, pays for both columns
## (battle_defense_plan.cpp, send_sides). A wall with no place to attack still leaves one.
static func pays_both(w: SimWorld, gold: int) -> bool:
	var squads := pair_squads(w)
	if squads == 0:
		return false
	var cheapest := mini(
		w.db.get_unit(&"swordsman").cost_gold,
		mini(w.db.get_unit(&"archer").cost_gold, w.db.get_unit(&"militia").cost_gold)
	)
	var ladder := DataConvert.to_int(w.db.rules.director.engine_cost.get("ladder"))
	return gold / 2 >= ladder + cheapest * squads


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
			rule.side_front_wait_ticks,
			pair_squads(w)
		]
	)
	return DataConvert.to_bool(kernel.call(&"side_fronts", generation, data))
