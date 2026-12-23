extends RefCounted
## One role and anti-mage multiplier per (kind,team) bootstrap definition.
## No target, clock, RNG value or decision is supplied after initialization.
const ROLES: Array[StringName] = [
	&"",
	&"fire_mage",
	&"frost_mage",
	&"life_mage",
	&"curse_mage",
	&"patriarch",
	&"witch_hunter",
	&"faith_sword",
	&"badh_rodakh"
]
const TRAITS: Array[StringName] = [
	&"mage",
	&"magic_fire",
	&"magic_frost",
	&"magic_heal",
	&"magic_curse",
	&"patriarch",
	&"steadfast",
	&"order",
	&"hunter",
	&"specialist"
]


static func encode(w: SimWorld) -> PackedFloat64Array:
	var m := w.db.rules.magic
	var o := w.db.rules.orders
	var packet := PackedFloat64Array(
		[
			m.ward_range,
			m.ward_damage_factor,
			m.frost_slow,
			m.fire_splash_radius,
			m.mage_splash_radius,
			m.heal_range,
			w.db.rules.tactics.crowd_pull,
			m.frost_ticks,
			m.curse_ticks,
			m.curse_shock,
			m.curse_shock_cap,
			m.fire_splash_damage,
			m.fire_splash_warded,
			m.mage_splash_damage,
			m.mage_splash_warded,
			m.surge_shots,
			o.patriarch_volley,
			o.patriarch_splash_percent,
			m.heal_amount,
			m.heal_interval_ticks,
			o.patriarch_heal_targets,
			o.patriarch_heal_interval_ticks,
			m.surge_min_ticks,
			m.surge_max_ticks,
			m.surge_window_ticks,
			m.grenade_splash_radius,
			m.grenade_splash_damage
		]
	)
	for squad in w.squads:
		if squad.def.id == &"patriarch" and w.db.legacy_patriarch:
			return PackedFloat64Array()
		var key := &"curse_mage" if squad.def.id == &"necromancer" else squad.def.id
		packet.append(maxi(0, ROLES.find(key)))
		packet.append(squad.def.bonus_vs.get(&"mage", 1.0) as float)
		var id := String(squad.def.id)
		packet.append(o.aura_range.get(id, 0.0) as float)
		packet.append(o.aura_percent.get(id, 0) as int)
	return packet
