class_name FieldMedic
extends RefCounted
## Medics (units tagged "healer") tend the wounded in every battle, field or siege: each medic
## treats the most wounded soldier of its side within reach on its own level (wall walk or
## ground), once every troops.medic_interval. A wounded soldier who heals past half health
## returns to the line. Numbers come from the "troops" section of data/rules.json.
## Before 0.14.0 the whole medic squad healed one soldier a second, and only in sieges.


static func treat(world: SimWorld, squad: SimSquad) -> void:
	if squad.routed or not squad.def.has_tag(&"healer"):
		return
	var rules := world.db.rules.troops
	if (world.tick + squad.id) % rules.medic_interval_ticks != 0:
		return
	var nearby: Array[SimUnit] = []
	var tended: Array[SimUnit] = []
	for medic in squad.members:
		nearby.clear()
		world.grid.query_radius(medic.pos, rules.medic_range, nearby)
		var patient := _patient(medic, nearby, tended, rules.medic_range)
		if patient == null:
			continue
		tended.append(patient)
		patient.hp = mini(patient.def.max_hp, patient.hp + rules.medic_heal)
		if patient.hp * 2 >= patient.def.max_hp:
			patient.withdrawing = false


## The most wounded (lowest share of health) living ally in reach not yet tended this round;
## ties go to the lower unit id so the choice does not depend on grid order.
static func _patient(
	medic: SimUnit, nearby: Array[SimUnit], tended: Array[SimUnit], reach: float
) -> SimUnit:
	var best: SimUnit = null
	var best_share := 1.0
	for unit in nearby:
		if unit.team != medic.team or not unit.is_alive() or unit.hp >= unit.def.max_hp:
			continue
		if unit.z != medic.z or unit.pos.distance_squared_to(medic.pos) > reach * reach:
			continue
		if tended.has(unit):
			continue
		var share := float(unit.hp) / float(unit.def.max_hp)
		if share < best_share or (share == best_share and best != null and unit.id < best.id):
			best = unit
			best_share = share
	return best
